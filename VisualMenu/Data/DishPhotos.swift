import CoreGraphics
import Foundation
import MenuCore
import Observation
import UIKit

/// Finds, loads and remembers dish pictures for the interface.
@Observable
final class DishPhotos {
    /// Progress of the search for one dish. The picture itself lives on the dish record.
    enum Status { case searching, unavailable, failed }

    private(set) var status: [UUID: Status] = [:]

    @ObservationIgnored let resolver: ImageResolver
    @ObservationIgnored private let store: ImageStore
    @ObservationIgnored private let personalFolder: URL
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let decoded = NSCache<NSString, UIImage>()

    init(resolver: ImageResolver, store: ImageStore, personalFolder: URL, settings: AppSettings) {
        self.resolver = resolver
        self.store = store
        self.personalFolder = personalFolder
        self.settings = settings
        decoded.totalCostLimit = 120_000_000
    }

    // MARK: Finding

    /// Makes sure the dish has a picture when one can be found. Safe to call for every visible dish.
    func find(for dish: DishRecord) async {
        if let image = dish.image {
            if FileManager.default.fileExists(atPath: url(for: image).path) { return }
            dish.image = nil
        }
        let policy = settings.imagePolicy
        guard policy.allowsOnlineSearch || policy.allowsGeneration else {
            status[dish.id] = .unavailable
            return
        }
        guard status[dish.id] != .searching else { return }
        status[dish.id] = .searching
        let query = await query(for: dish)
        let outcome = await resolver.resolve(query, policy: policy)
        guard !dish.isDeleted, dish.modelContext != nil else { return }
        switch outcome {
        case .found(let image):
            // Somebody may have chosen a picture by hand in the meantime.
            if dish.image == nil { dish.image = image }
            status[dish.id] = nil
        case .unavailable: status[dish.id] = .unavailable
        case .failed: status[dish.id] = Task.isCancelled ? nil : .failed
        }
    }

    /// Fills in every dish, then goes back to those whose photo service was busy, after giving it a rest.
    func findRemaining(in menu: MenuRecord, retryingAfter pauses: [Duration]) async {
        await findRemaining(in: menu)
        for pause in pauses {
            guard !menu.isDeleted, menu.dishes.contains(where: { status[$0.id] == .failed }) else { return }
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, !menu.isDeleted else { return }
            for dish in menu.dishes where status[dish.id] == .failed { status[dish.id] = nil }
            await findRemaining(in: menu)
        }
    }

    /// Fills in the dishes that have not been on screen yet, so the menu works offline later.
    func findRemaining(in menu: MenuRecord) async {
        let waiting = menu.sections.flatMap { menu.dishes(in: $0) }.filter { $0.image == nil && status[$0.id] == nil }
        for dish in waiting { queue[dish.id] = dish }
        let ids = waiting.map(\.id)
        defer { for id in ids { queue[id] = nil } }
        await withTaskGroup(of: Void.self) { group in
            var pending = ids.makeIterator()
            for _ in 0..<2 {
                if let id = pending.next() { group.addTask { await self.findQueued(id) } }
            }
            while await group.next() != nil {
                guard !Task.isCancelled, let id = pending.next() else { continue }
                group.addTask { await self.findQueued(id) }
            }
        }
        if !menu.isDeleted { try? menu.modelContext?.save() }
    }

    @ObservationIgnored private var queue: [UUID: DishRecord] = [:]

    private func findQueued(_ id: UUID) async {
        guard let dish = queue[id], !dish.isDeleted, dish.modelContext != nil else { return }
        await find(for: dish)
    }

    func retry(_ dish: DishRecord) async {
        status[dish.id] = nil
        await resolver.forget(await query(for: dish))
        await find(for: dish)
    }

    func query(for dish: DishRecord) async -> DishImageQuery {
        let context = dish.menu?.context ?? MenuContext()
        let isBeverage = dish.menu?.sections.first { $0.id == dish.sectionID }?.isBeverages ?? false
        return await Self.query(name: dish.name, details: dish.details, context: context, isBeverage: isBeverage, restaurantImageURL: dish.restaurantImageURL)
    }

    @concurrent
    private static func query(name: String, details: String?, context: MenuContext, isBeverage: Bool, restaurantImageURL: URL?) async -> DishImageQuery {
        let match = DishIdentifier().match(name: name, details: details, context: context)
        return DishImageQuery(name: name, details: details, languageCode: context.languageCode, cuisine: context.dominantCuisine, match: match, isBeverage: isBeverage, restaurantImageURL: restaurantImageURL)
    }

    // MARK: Explaining

    static var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// General knowledge about the dish in the app's language, written once and kept with the dish.
    func explanation(for dish: DishRecord) async -> DishExplanation? {
        let language = Self.language
        if let known = dish.explanations[language] { return known }
        let match = await query(for: dish).match
        let answer = DishExplainer.explanation(name: dish.name, details: dish.details, match: match, language: language)
        if let answer, !dish.isDeleted, dish.modelContext != nil { dish.explanations[language] = answer }
        return answer
    }

    // MARK: Choosing by hand

    func use(_ candidate: ImageCandidate, for dish: DishRecord) async throws {
        dish.image = try await resolver.adopt(candidate, for: await query(for: dish))
        status[dish.id] = nil
    }

    func generate(for dish: DishRecord) async throws {
        guard settings.imagePolicy.allowsGeneration else { return }
        dish.image = try await resolver.generate(for: await query(for: dish))
        status[dish.id] = nil
        try dish.modelContext?.save()
    }

    /// Forgets dishes without a picture so they are looked up again under new permissions.
    func reconsiderMissing() {
        status = status.filter { $0.value == .searching }
    }

    func use(_ image: CGImage, source: ImageSourceKind, provider: String, for dish: DishRecord) throws {
        guard let data = PageImage.jpegData(from: image, quality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: personalFolder, withIntermediateDirectories: true)
        // Pictures made or added by hand cannot be fetched again, so they live outside the clearable cache.
        let fileName = "\(personalPrefix)\(UUID().uuidString).jpg"
        try data.write(to: personalFolder.appending(path: fileName), options: .atomic)
        dish.image = DishImage(source: source, provider: provider, fileName: fileName, subject: dish.displayName, confidence: 1)
        status[dish.id] = nil
    }

    func removePicture(from dish: DishRecord) {
        dish.image = nil
        status[dish.id] = .unavailable
    }

    // MARK: Loading

    private let personalPrefix = "own-"

    func url(for image: DishImage) -> URL {
        image.fileName.hasPrefix(personalPrefix) ? personalFolder.appending(path: image.fileName) : store.url(for: image.fileName)
    }

    func cached(_ image: DishImage, pixels: Int) -> UIImage? { decoded.object(forKey: "\(image.fileName)@\(pixels)" as NSString) }

    func load(_ image: DishImage, pixels: Int) async -> UIImage? {
        if let ready = cached(image, pixels: pixels) { return ready }
        guard let bitmap = await Self.decode(url(for: image), pixels: pixels) else { return nil }
        let picture = UIImage(cgImage: bitmap)
        decoded.setObject(picture, forKey: "\(image.fileName)@\(pixels)" as NSString, cost: bitmap.bytesPerRow * bitmap.height)
        return picture
    }

    @concurrent
    private static func decode(_ url: URL, pixels: Int) async -> CGImage? {
        PageImage.decode(contentsOf: url, maxPixelSize: pixels)
    }

    func downloadedBytes() async -> Int { await store.totalBytes() }

    func clearDownloads() async {
        decoded.removeAllObjects()
        status = [:]
        await resolver.reset()
    }

    func clearEverything() async {
        await clearDownloads()
        try? FileManager.default.removeItem(at: personalFolder)
    }
}
