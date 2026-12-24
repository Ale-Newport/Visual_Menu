import CoreGraphics
import Foundation

public enum ImportError: Error, Equatable, Sendable {
    case unsupportedFile
    case protectedPDF
    case emptyDocument
}

/// Renders PDF pages so digital menus go through the same reading pipeline as paper ones.
///
/// Embedded PDF text is deliberately not used: its order rarely follows the visual layout of a menu.
public struct PDFPages: @unchecked Sendable {
    // CGPDFDocument is immutable after opening, and pages are only read.
    private let document: CGPDFDocument
    public static let maximumPages = 40

    public init(data: Data) throws {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider) else { throw ImportError.unsupportedFile }
        if document.isEncrypted, !document.isUnlocked, !document.unlockWithPassword("") { throw ImportError.protectedPDF }
        guard document.numberOfPages > 0 else { throw ImportError.emptyDocument }
        self.document = document
    }

    public var count: Int { min(document.numberOfPages, Self.maximumPages) }
    public var isTruncated: Bool { document.numberOfPages > Self.maximumPages }

    /// Renders a zero-based page at a width that keeps small print legible.
    public func render(_ index: Int, pixelWidth: CGFloat = 1700) -> CGImage? {
        guard let page = document.page(at: index + 1) else { return nil }
        let box = page.getBoxRect(.cropBox)
        let isSideways = page.rotationAngle % 180 != 0
        let size = isSideways ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 1, size.height > 1 else { return nil }
        // Web pages become one very tall page; cap the pixels rather than the page.
        let scale = min(pixelWidth / size.width, (60_000_000 / (size.width * size.height)).squareRoot())
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        // Undo the page rotation by hand: CGPDFPage's own transform never scales up.
        switch ((page.rotationAngle % 360) + 360) % 360 {
        case 90: context.translateBy(x: 0, y: size.height); context.rotate(by: -.pi / 2)
        case 180: context.translateBy(x: size.width, y: size.height); context.rotate(by: .pi)
        case 270: context.translateBy(x: size.width, y: 0); context.rotate(by: .pi / 2)
        default: break
        }
        context.translateBy(x: -box.minX, y: -box.minY)
        context.interpolationQuality = .high
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
