import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Decoding, geometry and tone helpers for page images.
public enum PageImage {
    static let context = CIContext(options: [.cacheIntermediates: false])

    /// Decodes with the EXIF orientation applied, limiting the longest side to keep memory in check.
    public static func decode(_ data: Data, maxPixelSize: Int = 4032) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    public static func decode(contentsOf url: URL, maxPixelSize: Int = 4032) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return thumbnail(from: source, maxPixelSize: maxPixelSize)
    }

    private static func thumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    public static func jpegData(from image: CGImage, quality: Double = 0.8) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Finds the sheet of paper in a photo and flattens it. Returns `nil` when no clear page is visible.
    public static func flattenDocument(in image: CGImage) async -> CGImage? {
        guard let observation = try? await DetectDocumentSegmentationRequest().perform(on: image), observation.confidence > 0.8 else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let corners = [observation.topLeft, observation.topRight, observation.bottomRight, observation.bottomLeft].map { CGPoint(x: $0.x * width, y: $0.y * height) }
        let area = polygonArea(corners) / (width * height)
        // A tiny quad is probably a card on the table; a full-frame one has nothing left to correct.
        guard area > 0.25, area < 0.97, isConvex(corners) else { return nil }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = CIImage(cgImage: image)
        filter.topLeft = corners[0]
        filter.topRight = corners[1]
        filter.bottomRight = corners[2]
        filter.bottomLeft = corners[3]
        guard let output = filter.outputImage, output.extent.width > 200, output.extent.height > 200 else { return nil }
        return context.createCGImage(output, from: output.extent)
    }

    /// Evens out dim lighting and soft contrast before a second recognition attempt.
    public static func enhanced(_ image: CGImage) -> CGImage? {
        let enhancer = CIFilter.documentEnhancer()
        enhancer.inputImage = CIImage(cgImage: image)
        enhancer.amount = 1
        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = enhancer.outputImage
        sharpen.radius = 2.5
        sharpen.intensity = 0.6
        guard let output = sharpen.outputImage else { return nil }
        return context.createCGImage(output, from: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    public static func rotated(_ image: CGImage, _ orientation: CGImagePropertyOrientation) -> CGImage? {
        let output = CIImage(cgImage: image).oriented(orientation)
        return context.createCGImage(output, from: output.extent)
    }

    public static func crop(_ image: CGImage, to unitRect: CGRect, padding: CGFloat = 0.02) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let rect = CGRect(
            x: (unitRect.minX - padding) * bounds.width,
            y: (unitRect.minY - padding * 0.6) * bounds.height,
            width: (unitRect.width + padding * 2) * bounds.width,
            height: (unitRect.height + padding * 1.2) * bounds.height
        ).intersection(bounds).integral
        guard !rect.isEmpty else { return nil }
        return image.cropping(to: rect)
    }

    private static func polygonArea(_ points: [CGPoint]) -> CGFloat {
        var sum: CGFloat = 0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            sum += points[index].x * next.y - next.x * points[index].y
        }
        return abs(sum) / 2
    }

    private static func isConvex(_ points: [CGPoint]) -> Bool {
        var signs = Set<Bool>()
        for index in points.indices {
            let a = points[index], b = points[(index + 1) % 4], c = points[(index + 2) % 4]
            signs.insert((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) > 0)
        }
        return signs.count == 1
    }
}
