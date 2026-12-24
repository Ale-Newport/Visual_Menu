import Foundation
import MenuCore
import Observation
import PhotosUI
import SwiftUI

/// What the person gave the app to read.
enum ScanInput {
    /// Pages cropped by the document camera.
    case documents([Data])
    case photos([PhotosPickerItem])
    case file(URL)
    case link(URL)
    case sample
}

enum ScanFailure: Error, Equatable {
    case offline, unsupportedFile, protectedPDF, unreachable, unknown
}

/// One run from input to saved menu.
@Observable
final class ScanSession: Identifiable {
    enum Phase: Equatable {
        case opening
        case reading
        case finished(MenuRecord, isRepeat: Bool)
        /// Nothing that looks like a menu was found. A QR code on the page may lead to one.
        case empty(link: URL?)
        case failed(ScanFailure)
    }

    struct FoundDish: Identifiable, Equatable {
        var id: String
        var name: String
        var price: String?
    }

    let id = UUID()
    private(set) var phase = Phase.opening
    private(set) var pageImage: UIImage?
    private(set) var lines: [CGRect] = []
    private(set) var dishes: [FoundDish] = []
    private(set) var pageNumber = 1
    private(set) var pageCount = 1
    private(set) var unreadablePages = 0

    @ObservationIgnored private var input: ScanInput
    @ObservationIgnored private let services: AppServices
    /// Set when pages are added to a menu that already exists.
    @ObservationIgnored private let target: Target?
    @ObservationIgnored private var task: Task<Void, Never>?

    enum Target {
        case append(MenuRecord)
        case replace(MenuRecord, page: Int)

        var menu: MenuRecord {
            switch self { case .append(let menu), .replace(let menu, _): menu }
        }
    }

    init(_ input: ScanInput, services: AppServices, target: Target? = nil) {
        self.input = input
        self.services = services
        self.target = target
    }

    func start() {
        guard task == nil else { return }
        phase = .opening
        task = Task { await run() }
    }

    func cancel() {
        task?.cancel()
        task = nil
        if case .finished = phase { return }
        // Pages of an unfinished scan have no menu to belong to.
        if target == nil { services.library.files.deleteAll(menu: id) }
    }

    func retry() {
        cancel()
        dishes = []
        lines = []
        pageImage = nil
        start()
    }

    func open(_ link: URL) {
        input = .link(link)
        retry()
    }

    // MARK: Work

    private func run() async {
        do {
            switch input {
            case .documents(let pages): try await read(pages.map(PageSource.page), origin: .camera)
            case .photos(let items): try await read(try await load(items), origin: .photos)
            case .file(let url): try await read(file: url)
            case .link(let url): try await read(link: url)
            case .sample:
                guard let url = Bundle.main.url(forResource: "SampleMenu", withExtension: "jpg") else { throw ScanFailure.unknown }
                try await read([.page(try Data(contentsOf: url))], origin: .sample)
            }
        } catch is CancellationError {
        } catch let failure as ScanFailure {
            phase = .failed(failure)
        } catch ImportError.protectedPDF {
            phase = .failed(.protectedPDF)
        } catch is ImportError {
            phase = .failed(.unsupportedFile)
        } catch HTTPError.offline {
            phase = .failed(.offline)
        } catch let error as URLError {
            if !Task.isCancelled { phase = .failed(error.code == .notConnectedToInternet ? .offline : .unreachable) }
        } catch is HTTPError {
            phase = .failed(.unreachable)
        } catch {
            if !Task.isCancelled { phase = .failed(.unknown) }
        }
    }

    private func load(_ items: [PhotosPickerItem]) async throws -> [PageSource] {
        var sources: [PageSource] = []
        for item in items {
            try Task.checkCancellation()
            if let data = try await item.loadTransferable(type: Data.self) { sources.append(.photo(data)) }
        }
        guard !sources.isEmpty else { throw ScanFailure.unsupportedFile }
        return sources
    }

    private func read(file url: URL) async throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        if data.starts(with: Data("%PDF".utf8)) {
            try await read(pdf: data, origin: .pdf)
        } else {
            try await read([.photo(data)], origin: .photos)
        }
    }

    private func read(pdf data: Data, origin: MenuOrigin, sourceURL: URL? = nil) async throws {
        let pages = try PDFPages(data: data)
        try await read((0..<pages.count).map { .pdf(pages, index: $0) }, origin: origin, sourceURL: sourceURL)
    }

    private func read(link url: URL, followsFiles: Bool = true) async throws {
        let linked = try await MenuLink.open(url, client: services.client)
        switch linked {
        case .pdf(let data): try await read(pdf: data, origin: .web, sourceURL: url)
        case .image(let data): try await read([.photo(data)], origin: .web, sourceURL: url)
        case .webPage(let address):
            let page = try await WebMenuLoader().load(address)
            try Task.checkCancellation()
            if target == nil, let menu = StructuredMenu.parse(jsonBlocks: page.jsonBlocks, pageURL: page.url), menu.dishes.count >= 3 {
                show(menu)
                return try finish(menu, pages: [], origin: .web, sourceURL: url)
            }
            try await read(pdf: page.rendering, origin: .web, sourceURL: url)
            // Many QR codes open a landing page whose only content is a link to the actual menu.
            if case .empty = phase, followsFiles, let file = page.menuFiles.first {
                try await read(link: file, followsFiles: false)
            }
        }
    }

    private func read(_ sources: [PageSource], origin: MenuOrigin, sourceURL: URL? = nil) async throws {
        phase = .reading
        pageCount = sources.count
        pageNumber = 1
        unreadablePages = 0
        let files = services.library.files
        let owner = target?.menu.id ?? id

        var earlier = target?.menu.pages ?? []
        var firstIndex = (earlier.map(\.index).max() ?? -1) + 1
        if case .replace(_, let page) = target {
            earlier.removeAll { $0.index == page }
            firstIndex = page
        }
        var pages = earlier
        var menu: ParsedMenu?
        for try await event in services.scanner.scan(sources, startingAt: firstIndex, alreadyRead: earlier) {
            switch event {
            case .prepared(let index, let image):
                pageNumber = index - firstIndex + 1
                lines = []
                pageImage = UIImage(cgImage: image)
            case .read(let page, let structure):
                pageImage = UIImage(cgImage: page.image)
                lines = page.recognized.lines.map(\.rect)
                pages.append(page.recognized)
                menu = structure
                show(structure)
                try? await files.save(page.image, menu: owner, page: page.recognized.index)
            case .unreadable:
                unreadablePages += 1
            }
        }
        try Task.checkCancellation()
        if unreadablePages == sources.count { throw ScanFailure.unsupportedFile }
        guard let menu, !menu.isEmpty else {
            phase = .empty(link: pages.flatMap(\.barcodes).lazy.compactMap(MenuLink.url(from:)).first)
            return
        }
        try finish(menu, pages: pages.sorted { $0.index < $1.index }, origin: origin, sourceURL: sourceURL)
    }

    private func show(_ menu: ParsedMenu) {
        dishes = menu.dishes.enumerated().map { FoundDish(id: "\($0.offset)-\($0.element.name)", name: MenuText.display($0.element.name), price: $0.element.prices.first?.formatted()) }
    }

    private func finish(_ parsed: ParsedMenu, pages: [RecognizedPage], origin: MenuOrigin, sourceURL: URL?) throws {
        if let target {
            // Pages may have been scanned out of order, so the structure is rebuilt from all of them.
            try services.library.update(target.menu, with: MenuParser().parse(pages), pages: pages)
            phase = .finished(target.menu, isRepeat: false)
        } else {
            let saved = try services.library.save(parsed, pages: pages, origin: origin, sourceURL: sourceURL)
            services.library.files.adopt(from: id, to: saved.menu.id)
            phase = .finished(saved.menu, isRepeat: saved.previous != nil)
        }
    }
}
