import CoreGraphics
import Foundation
import ImageIO
import Vision

public protocol TextRecognizing: Sendable {
    /// Reads a page. The returned image is the one the coordinates refer to, which may have been rotated.
    func recognize(_ image: CGImage, pageIndex: Int) async throws -> (page: RecognizedPage, image: CGImage)
}

/// On-device text recognition with rotation recovery and a second pass for difficult lighting.
public struct VisionTextRecognizer: TextRecognizing {
    /// Preferred languages, most likely first. Vision still detects others automatically.
    public var languages: [String]

    public init(languages: [String] = ["es-ES", "en-US", "fr-FR", "it-IT", "de-DE", "pt-BR"]) {
        self.languages = languages
    }

    public func recognize(_ image: CGImage, pageIndex: Int) async throws -> (page: RecognizedPage, image: CGImage) {
        let slices = Self.slices(for: image)
        if slices.count > 1 { return (try await recognizeTall(image, slices: slices, pageIndex: pageIndex), image) }

        var bestImage = image
        var best = try await read(image)
        try Task.checkCancellation()

        if let correction = Self.rotationCorrection(for: best), let rotated = PageImage.rotated(image, correction) {
            let lines = try await read(rotated)
            if Self.score(lines) > Self.score(best) * 0.9 { (best, bestImage) = (lines, rotated) }
        } else if Self.score(best) < 40 {
            for orientation in [CGImagePropertyOrientation.right, .left, .down] {
                try Task.checkCancellation()
                guard let rotated = PageImage.rotated(image, orientation) else { continue }
                let lines = try await read(rotated)
                if Self.score(lines) > Self.score(best) * 1.3 { (best, bestImage) = (lines, rotated) }
            }
        }

        if Self.meanConfidence(best) < 0.55 || best.count < 4, let enhanced = PageImage.enhanced(bestImage) {
            try Task.checkCancellation()
            let lines = try await read(enhanced)
            if Self.score(lines) > Self.score(best) * 1.05 { best = lines }
        }

        let barcodes = best.count < 6 ? await Self.barcodes(in: bestImage) : []
        let page = RecognizedPage(index: pageIndex, lines: best, aspectRatio: Double(bestImage.width) / Double(bestImage.height), barcodes: barcodes)
        return (page, bestImage)
    }

    public static func barcodes(in image: CGImage) async -> [String] {
        var request = DetectBarcodesRequest()
        request.symbologies = [.qr]
        let observations = (try? await request.perform(on: image)) ?? []
        return observations.compactMap(\.payloadString)
    }

    // MARK: Reading

    private func read(_ image: CGImage) async throws -> [TextLine] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let supported = Set(request.supportedRecognitionLanguages.map(\.minimalIdentifier))
        let preferred = languages.map(Locale.Language.init(identifier:)).filter { supported.contains($0.minimalIdentifier) }
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        let width = Double(image.width), height = Double(image.height)
        return try await request.perform(on: image).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox.cgRect
            let dx = (observation.topRight.x - observation.topLeft.x) * width
            // Vision's origin is bottom-left; flip so positive angles descend.
            let dy = -(observation.topRight.y - observation.topLeft.y) * height
            return TextLine(
                text: candidate.string,
                rect: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height),
                confidence: Double(candidate.confidence),
                angle: atan2(dy, dx)
            )
        }
    }

    /// Long screenshots and web pages are read in overlapping slices so small type keeps its resolution.
    private func recognizeTall(_ image: CGImage, slices: [CGRect], pageIndex: Int) async throws -> RecognizedPage {
        var merged: [TextLine] = []
        let height = CGFloat(image.height)
        for slice in slices {
            try Task.checkCancellation()
            guard let part = image.cropping(to: slice) else { continue }
            for var line in try await read(part) {
                line.rect = CGRect(
                    x: line.rect.minX,
                    y: (slice.minY + line.rect.minY * slice.height) / height,
                    width: line.rect.width,
                    height: line.rect.height * slice.height / height
                )
                let touchesEdge = line.rect.minY * height < slice.minY + 3 && slice.minY > 0 || line.rect.maxY * height > slice.maxY - 3 && slice.maxY < height
                if touchesEdge { continue }
                let isRepeat = merged.suffix(80).contains { other in
                    let overlap = other.rect.intersection(line.rect)
                    return !overlap.isNull && overlap.height > min(other.rect.height, line.rect.height) * 0.5 && overlap.width > min(other.rect.width, line.rect.width) * 0.5
                }
                if !isRepeat { merged.append(line) }
            }
        }
        return RecognizedPage(index: pageIndex, lines: merged, aspectRatio: Double(image.width) / Double(image.height))
    }

    static func slices(for image: CGImage) -> [CGRect] {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        guard height / width > 2.6 else { return [CGRect(x: 0, y: 0, width: width, height: height)] }
        let sliceHeight = (width * 1.5).rounded(), overlap = (width * 0.12).rounded()
        var result: [CGRect] = []
        var y: CGFloat = 0
        while y < height {
            let bottom = min(height, y + sliceHeight)
            result.append(CGRect(x: 0, y: y, width: width, height: bottom - y))
            if bottom >= height { break }
            y += sliceHeight - overlap
        }
        return result
    }

    // MARK: Quality

    static func score(_ lines: [TextLine]) -> Double {
        lines.reduce(0) { $0 + $1.confidence * Double(min($1.text.count, 40)) }
    }

    static func meanConfidence(_ lines: [TextLine]) -> Double {
        lines.isEmpty ? 0 : lines.reduce(0) { $0 + $1.confidence } / Double(lines.count)
    }

    /// Vision often reads sideways text and reports its baseline, which tells us how to turn the page.
    static func rotationCorrection(for lines: [TextLine]) -> CGImagePropertyOrientation? {
        let angles = lines.filter { $0.text.count > 4 }.map(\.angle)
        guard angles.count >= 3 else { return nil }
        let quarter = Double.pi / 4
        let down = angles.count { $0 > quarter && $0 < 3 * quarter }
        let up = angles.count { $0 < -quarter && $0 > -3 * quarter }
        let flipped = angles.count { abs($0) >= 3 * quarter }
        let majority = angles.count / 2
        if down > majority { return .left }
        if up > majority { return .right }
        if flipped > majority { return .down }
        return nil
    }
}
