import CoreGraphics
import Foundation

/// One page waiting to be read.
public enum PageSource: Sendable {
    /// A photo that may show a table around the menu.
    case photo(Data)
    /// An image that is already cropped to the page, such as a document scan or a screenshot.
    case page(Data)
    case pdf(PDFPages, index: Int)
}

public struct ScannedPage: Sendable {
    public var recognized: RecognizedPage
    /// The image the recognised coordinates refer to.
    public var image: CGImage
}

public enum ScanEvent: Sendable {
    /// The page is ready to show while its text is being read.
    case prepared(index: Int, image: CGImage)
    /// A page was read. `menu` holds everything understood so far.
    case read(ScannedPage, menu: ParsedMenu)
    /// The page could not be opened. The rest continues.
    case unreadable(index: Int)
}

/// Runs capture → preprocessing → recognition → structure for a set of pages, one page in memory at a time.
public actor MenuScanner {
    private let recognizer: any TextRecognizing
    private let parser = MenuParser()

    public init(recognizer: any TextRecognizing = VisionTextRecognizer()) {
        self.recognizer = recognizer
    }

    /// Loads the recognition model ahead of the first scan, which is otherwise noticeably slower.
    public func prewarm() async {
        guard let context = CGContext(data: nil, width: 320, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 120))
        guard let image = context.makeImage() else { return }
        _ = try? await recognizer.recognize(image, pageIndex: 0)
    }

    /// Reads the pages in order. Dropping the stream cancels the work.
    public nonisolated func scan(_ sources: [PageSource], startingAt firstIndex: Int = 0, alreadyRead: [RecognizedPage] = []) -> AsyncThrowingStream<ScanEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                var pages = alreadyRead
                do {
                    for (offset, source) in sources.enumerated() {
                        try Task.checkCancellation()
                        let index = firstIndex + offset
                        guard let image = await self.prepare(source) else {
                            continuation.yield(.unreadable(index: index))
                            continue
                        }
                        continuation.yield(.prepared(index: index, image: image))
                        let page = try await self.read(image, index: index)
                        pages.append(page.recognized)
                        continuation.yield(.read(page, menu: await self.structure(pages)))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Rebuilds the menu from pages that were read earlier.
    public func structure(_ pages: [RecognizedPage]) -> ParsedMenu { parser.parse(pages) }

    private func prepare(_ source: PageSource) async -> CGImage? {
        switch source {
        case .photo(let data):
            guard let image = PageImage.decode(data) else { return nil }
            return await PageImage.flattenDocument(in: image) ?? image
        case .page(let data): return PageImage.decode(data, maxPixelSize: 12_000)
        case .pdf(let document, let index): return document.render(index)
        }
    }

    private func read(_ image: CGImage, index: Int) async throws -> ScannedPage {
        let (page, upright) = try await recognizer.recognize(image, pageIndex: index)
        return ScannedPage(recognized: page, image: upright)
    }
}
