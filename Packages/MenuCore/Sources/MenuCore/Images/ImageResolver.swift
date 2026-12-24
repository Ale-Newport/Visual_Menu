import CoreGraphics
import Foundation

public struct ImagePolicy: Hashable, Sendable {
    public var allowsOnlineSearch: Bool
    /// Requires both a configured server and the person's consent.
    public var allowsGeneration: Bool

    public init(allowsOnlineSearch: Bool = true, allowsGeneration: Bool = false) {
        self.allowsOnlineSearch = allowsOnlineSearch
        self.allowsGeneration = allowsGeneration
    }
}

public enum ImageOutcome: Sendable, Equatable {
    case found(DishImage)
    /// Nothing suitable exists; the interface shows its fallback.
    case unavailable
    /// The network or a provider failed, so trying again later may work.
    case failed
}

/// Finds the best honest picture for a dish: restaurant photo, curated photo, licensed search, then illustration.
public actor ImageResolver {
    private let store: ImageStore
    private let client: any HTTPClient
    private let providers: [any DishImageProvider]
    private let generator: (any DishImageGenerator)?
    private let verifier: any FoodVerifying
    private let index: ResolutionIndex

    private struct Flight {
        let id = UUID()
        var task: Task<ImageOutcome, Never>
        var waiters: Int
    }
    private var flights: [String: Flight] = [:]

    public init(store: ImageStore, client: any HTTPClient, providers: [any DishImageProvider], generator: (any DishImageGenerator)? = nil, verifier: any FoodVerifying = VisionFoodVerifier(), indexURL: URL? = nil) {
        self.store = store
        self.client = client
        self.providers = providers
        self.generator = generator
        self.verifier = verifier
        index = ResolutionIndex(fileURL: indexURL)
    }

    /// Resolves a picture. Equivalent dishes asked for at the same time share one piece of work, which is
    /// cancelled only when nobody is waiting for it any more.
    public func resolve(_ query: DishImageQuery, policy: ImagePolicy) async -> ImageOutcome {
        let key = query.cacheKey + (query.restaurantImageURL?.absoluteString ?? "")
        if let known = await index.image(for: key), store.contains(known.fileName) { return .found(known) }
        if await index.isKnownMiss(key, policy: policy) { return .unavailable }
        guard !Task.isCancelled else { return .failed }

        let flightKey = key + "#\(policy.allowsOnlineSearch)\(policy.allowsGeneration)"
        var flight = flights[flightKey] ?? Flight(task: Task { await self.work(query, key: key, policy: policy) }, waiters: 0)
        flight.waiters += 1
        flights[flightKey] = flight
        let (id, task) = (flight.id, flight.task)
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { await self.abandon(flightKey, id: id) }
        }
        if flights[flightKey]?.id == id { flights[flightKey] = nil }
        return Task.isCancelled ? .failed : outcome
    }

    /// Alternatives for the "choose another photo" screen, best first.
    public func alternatives(for query: DishImageQuery) async throws -> [ImageCandidate] {
        var result: [ImageCandidate] = []
        if let photo = query.match?.dish.image { result.append(Self.candidate(for: photo, dish: query.match!.dish)) }
        var failure: (any Error)?
        for provider in providers {
            do { result += try await provider.candidates(for: query) } catch { failure = error }
        }
        if result.isEmpty, let failure { throw failure }
        var seen = Set<URL>()
        // A score of zero means the title does not even name the dish.
        return result.filter { seen.insert($0.url).inserted && CandidateScorer.score($0, for: query) > 0 }.sorted { CandidateScorer.score($0, for: query) > CandidateScorer.score($1, for: query) }
    }

    /// Downloads a picture somebody picked by hand and remembers it for the same dish on other menus.
    public func adopt(_ candidate: ImageCandidate, for query: DishImageQuery) async throws -> DishImage {
        let image = try await download(candidate.url)
        let picture = try await persist(image, candidate: candidate, confidence: max(0.8, CandidateScorer.score(candidate, for: query)), key: candidate.url.absoluteString)
        await index.record(picture, for: query.cacheKey)
        return picture
    }

    /// Makes an illustration on request, replacing whatever was shown before. The caller has checked consent.
    public func generate(for query: DishImageQuery) async throws -> DishImage {
        guard let generator else { throw HTTPError.invalidResponse }
        return try await generate(with: generator, query: query, key: query.cacheKey)
    }

    /// Forgets a stored answer so the next request starts fresh.
    public func forget(_ query: DishImageQuery) async {
        await index.remove(query.cacheKey)
    }

    public func reset() async {
        flights.values.forEach { $0.task.cancel() }
        flights = [:]
        await index.removeAll()
        await store.removeAll()
    }

    // MARK: Pipeline

    private func abandon(_ key: String, id: UUID) {
        guard var flight = flights[key], flight.id == id else { return }
        flight.waiters -= 1
        flights[key] = flight
        if flight.waiters <= 0 {
            flight.task.cancel()
            // Someone asking again must get a fresh attempt, not the cancelled one.
            flights[key] = nil
        }
    }

    private func work(_ query: DishImageQuery, key: String, policy: ImagePolicy) async -> ImageOutcome {
        var sawFailure = false

        if policy.allowsOnlineSearch, let url = query.restaurantImageURL {
            do {
                let image = try await download(url)
                let candidate = ImageCandidate(url: url, provider: url.host() ?? "", title: query.name, page: url, reliability: 1)
                let picture = try await persist(image, candidate: candidate, confidence: 1, key: key, source: .restaurant)
                await index.record(picture, for: key)
                return .found(picture)
            } catch { sawFailure = true }
        }

        let curated = query.match.flatMap { match in match.dish.image.map { (match, $0) } }
        if policy.allowsOnlineSearch, let (match, photo) = curated, match.quality != .related {
            switch await fetchCurated(photo, match: match, key: key) {
            case .found(let picture): return .found(picture)
            case .failed: sawFailure = true
            case .unavailable: break
            }
        }

        if policy.allowsOnlineSearch, !query.isBeverage {
            for provider in providers {
                if Task.isCancelled { return .failed }
                do {
                    let floor = max(CandidateScorer.minimumScore, curated == nil ? 0 : (query.match?.score ?? 0))
                    let ranked = try await provider.candidates(for: query)
                        .map { ($0, CandidateScorer.score($0, for: query)) }
                        .filter { $0.1 >= floor }
                        .sorted { $0.1 > $1.1 }
                    for (candidate, score) in ranked.prefix(3) {
                        guard let image = try? await download(candidate.url) else { continue }
                        let verdict = await verifier.verdict(for: image)
                        guard verdict == .food || verdict == .unknown && score > 0.85 else { continue }
                        let picture = try await persist(image, candidate: candidate, confidence: score, key: key)
                        await index.record(picture, for: key)
                        return .found(picture)
                    }
                } catch {
                    sawFailure = true
                }
            }
        }

        // A photo of the same kind of dish still helps, and is labelled as similar.
        if policy.allowsOnlineSearch, let (match, photo) = curated, match.quality == .related {
            switch await fetchCurated(photo, match: match, key: key) {
            case .found(let picture): return .found(picture)
            case .failed: sawFailure = true
            case .unavailable: break
            }
        }

        if policy.allowsGeneration, let generator, !query.isBeverage, !Task.isCancelled {
            do { return .found(try await generate(with: generator, query: query, key: key)) } catch { sawFailure = true }
        }

        if Task.isCancelled || sawFailure { return .failed }
        if policy.allowsOnlineSearch { await index.recordMiss(key, policy: policy) }
        return .unavailable
    }

    private func generate(with generator: any DishImageGenerator, query: DishImageQuery, key: String) async throws -> DishImage {
        let generated = try await generator.generate(for: query)
        guard let image = PageImage.decode(generated.data, maxPixelSize: 1200) else { throw HTTPError.invalidResponse }
        let fileName = try await store.save(image, key: key + "#ai")
        let picture = DishImage(source: .generated, provider: generated.provider, fileName: fileName, subject: query.name, confidence: 0.6)
        await index.record(picture, for: key)
        return picture
    }

    private func fetchCurated(_ photo: LicensedPhoto, match: DishMatch, key: String) async -> ImageOutcome {
        do {
            // The file is shared by every menu name that maps to the same dish.
            let fileKey = photo.url.absoluteString
            let fileName = ImageStore.fileName(for: fileKey)
            let candidate = Self.candidate(for: photo, dish: match.dish)
            if store.contains(fileName) {
                let picture = Self.picture(candidate, confidence: match.score, fileName: fileName, source: .representative)
                await index.record(picture, for: key)
                return .found(picture)
            }
            let picture = try await persist(try await download(photo.url), candidate: candidate, confidence: match.score, key: fileKey)
            await index.record(picture, for: key)
            return .found(picture)
        } catch HTTPError.status(404) {
            return .unavailable
        } catch {
            return .failed
        }
    }

    private static func candidate(for photo: LicensedPhoto, dish: CatalogDish) -> ImageCandidate {
        ImageCandidate(url: photo.url, provider: "Wikimedia Commons", title: dish.names.first ?? dish.id, page: photo.page, author: photo.author, license: photo.license, licenseURL: photo.licenseURL, reliability: 1)
    }

    private static func picture(_ candidate: ImageCandidate, confidence: Double, fileName: String, source: ImageSourceKind) -> DishImage {
        DishImage(source: source, provider: candidate.provider, fileName: fileName, remoteURL: candidate.url, sourcePage: candidate.page, author: candidate.author, license: candidate.license, licenseURL: candidate.licenseURL, subject: candidate.title, confidence: confidence)
    }

    private func persist(_ image: CGImage, candidate: ImageCandidate, confidence: Double, key: String, source: ImageSourceKind = .representative) async throws -> DishImage {
        Self.picture(candidate, confidence: confidence, fileName: try await store.save(image, key: key), source: source)
    }

    private func download(_ url: URL) async throws -> CGImage {
        guard url.scheme == "https" else { throw HTTPError.invalidResponse }
        let (data, _) = try await client.data(for: URLRequest(url: url))
        guard let image = PageImage.decode(data, maxPixelSize: 1200), image.width >= 200, image.height >= 150 else { throw HTTPError.invalidResponse }
        return image
    }
}

/// Remembers which picture answered which dish, and which dishes have none.
actor ResolutionIndex {
    private struct Contents: Codable {
        var images: [String: DishImage] = [:]
        var misses: [String: Date] = [:]
    }

    private let fileURL: URL?
    private var contents: Contents
    private var saveTask: Task<Void, Never>?

    init(fileURL: URL?) {
        self.fileURL = fileURL
        contents = fileURL.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Contents.self, from: $0) } ?? Contents()
    }

    func image(for key: String) -> DishImage? { contents.images[key] }

    func isKnownMiss(_ key: String, policy: ImagePolicy) -> Bool {
        guard let date = contents.misses[key + "#\(policy.allowsGeneration)"] else { return false }
        return date.addingTimeInterval(7 * 86_400) > .now
    }

    func record(_ image: DishImage, for key: String) {
        contents.images[key] = image
        scheduleSave()
    }

    func recordMiss(_ key: String, policy: ImagePolicy) {
        contents.misses[key + "#\(policy.allowsGeneration)"] = .now
        scheduleSave()
    }

    func remove(_ key: String) {
        contents.images[key] = nil
        for suffix in ["#true", "#false"] { contents.misses[key + suffix] = nil }
        scheduleSave()
    }

    func removeAll() {
        contents = Contents()
        scheduleSave()
    }

    private func scheduleSave() {
        guard let fileURL else { return }
        saveTask?.cancel()
        let snapshot = contents
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
