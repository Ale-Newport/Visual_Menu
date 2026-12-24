import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import MenuCore

// MARK: Test doubles (these live only in the test target)

private final class StubClient: HTTPClient {
    typealias Handler = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let handler: Handler
    private let log = Mutex<[URLRequest]>([])
    var requests: [URLRequest] { log.withLock { $0 } }

    init(_ handler: @escaping Handler) { self.handler = handler }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        log.withLock { $0.append(request) }
        return try await handler(request)
    }

    static func response(_ data: Data, type: String = "image/jpeg", headers: [String: String] = [:], for request: URLRequest) -> (Data, HTTPURLResponse) {
        (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers.merging(["Content-Type": type]) { a, _ in a })!)
    }

    static func images() -> StubClient { StubClient { response(TestPixels.jpeg, for: $0) } }
    static func failing(_ error: any Error & Sendable) -> StubClient { StubClient { _ in throw error } }
}

private enum TestPixels {
    static let jpeg: Data = {
        let context = CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 0.8, green: 0.5, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        return PageImage.jpegData(from: context.makeImage()!)!
    }()
}

private struct FixedVerifier: FoodVerifying {
    var value: FoodVerdict = .food
    func verdict(for image: CGImage) async -> FoodVerdict { value }
}

private struct StubProvider: DishImageProvider {
    let name = "Stub"
    var result: Result<[ImageCandidate], HTTPError>
    func candidates(for query: DishImageQuery) async throws -> [ImageCandidate] { try result.get() }
}

private struct StubGenerator: DishImageGenerator {
    var result: Result<Data, HTTPError>
    func generate(for query: DishImageQuery) async throws -> GeneratedImage { GeneratedImage(data: try result.get(), provider: "Test model") }
}

@Suite("Image pipeline")
struct ImagePipelineTests {
    private let folder = URL.temporaryDirectory.appending(path: "ImagePipelineTests-\(UUID().uuidString)")
    private let identifier = DishIdentifier()

    private func resolver(_ client: any HTTPClient, providers: [any DishImageProvider] = [], generator: (any DishImageGenerator)? = nil, verdict: FoodVerdict = .food) -> ImageResolver {
        ImageResolver(store: ImageStore(directory: folder), client: client, providers: providers, generator: generator, verifier: FixedVerifier(value: verdict), indexURL: folder.appending(path: "index.json"))
    }

    private func query(_ name: String, details: String? = nil, restaurantImage: URL? = nil) -> DishImageQuery {
        DishImageQuery(name: name, details: details, languageCode: "es", match: identifier.match(name: name, details: details), restaurantImageURL: restaurantImage)
    }

    private func candidate(_ title: String, path: String = "a.jpg") -> ImageCandidate {
        ImageCandidate(url: URL(string: "https://img.example/\(path)")!, provider: "Stub", title: title, author: "Someone", license: "CC BY 4.0", width: 1600, height: 1200, reliability: 0.95)
    }

    private func image(_ outcome: ImageOutcome) -> DishImage? { if case .found(let image) = outcome { image } else { nil } }

    // MARK: Priority

    @Test("A photo published by the restaurant wins and is labelled as such")
    func restaurantFirst() async throws {
        let url = URL(string: "https://restaurant.example/pulpo.jpg")!
        let result = try #require(image(await resolver(StubClient.images()).resolve(query("Pulpo a la gallega", restaurantImage: url), policy: ImagePolicy())))
        #expect(result.source == .restaurant && result.isRestaurantSpecific)
        #expect(result.remoteURL == url)
        #expect(!result.allowsSharing)
    }

    @Test("A curated photo carries its full credit and is never presented as the restaurant's")
    func curated() async throws {
        let result = try #require(image(await resolver(StubClient.images()).resolve(query("Pulpo a la gallega"), policy: ImagePolicy())))
        #expect(result.source == .representative && !result.isRestaurantSpecific && !result.isGenerated)
        #expect(result.license?.isEmpty == false && result.author?.isEmpty == false && result.sourcePage != nil)
        #expect(ImageStore(directory: folder).contains(result.fileName))
    }

    @Test("Generation runs only with permission and is labelled as AI")
    func generation() async throws {
        let generator = StubGenerator(result: .success(TestPixels.jpeg))
        let dish = query("Sueño de la abuela Pilar")
        #expect(await resolver(StubClient.images(), generator: generator).resolve(dish, policy: ImagePolicy()) == .unavailable)
        let result = try #require(image(await resolver(StubClient.images(), generator: generator).resolve(dish, policy: ImagePolicy(allowsGeneration: true))))
        #expect(result.source == .generated && result.isGenerated)
        #expect(result.provider == "Test model" && result.license == nil)
    }

    @Test("A generator answering with something that is not an image is a failure, not a picture")
    func invalidGeneration() async {
        let generator = StubGenerator(result: .success(Data("<html>oops</html>".utf8)))
        #expect(await resolver(StubClient.images(), generator: generator).resolve(query("El Capricho"), policy: ImagePolicy(allowsGeneration: true)) == .failed)
    }

    @Test("Drinks and unknown names without a source end in the fallback")
    func beverage() async {
        var drink = DishImageQuery(name: "Viña Sol 2023", isBeverage: true)
        drink.languageCode = "es"
        let provider = StubProvider(result: .success([candidate("Viña Sol 2023")]))
        #expect(await resolver(StubClient.images(), providers: [provider]).resolve(drink, policy: ImagePolicy()) == .unavailable)
    }

    @Test("Pictures that do not show food are rejected")
    func notFood() async {
        let provider = StubProvider(result: .success([candidate("Zarangollo murciano")]))
        #expect(await resolver(StubClient.images(), providers: [provider], verdict: .notFood).resolve(query("Zarangollo murciano"), policy: ImagePolicy()) == .unavailable)
        #expect(image(await resolver(StubClient.images(), providers: [provider]).resolve(query("Zarangollo murciano extra"), policy: ImagePolicy())) != nil)
    }

    // MARK: Failure and recovery

    @Test("Offline is reported as a failure that can be retried, and the retry works")
    func offline() async {
        let dish = query("Pulpo a la gallega")
        #expect(await resolver(StubClient.failing(HTTPError.offline)).resolve(dish, policy: ImagePolicy()) == .failed)
        #expect(image(await resolver(StubClient.images()).resolve(dish, policy: ImagePolicy())) != nil)
    }

    @Test("One broken provider does not stop the next one")
    func providerFailure() async {
        let providers: [any DishImageProvider] = [StubProvider(result: .failure(.status(500))), StubProvider(result: .success([candidate("Zarangollo")]))]
        #expect(image(await resolver(StubClient.images(), providers: providers).resolve(query("Zarangollo"), policy: ImagePolicy()))?.provider == "Stub")
    }

    @Test("Answers survive a relaunch and need no network")
    func persistence() async throws {
        let dish = query("Pulpo a la gallega")
        let first = try #require(image(await resolver(StubClient.images()).resolve(dish, policy: ImagePolicy())))
        try await Task.sleep(for: .milliseconds(600))
        let offline = StubClient.failing(HTTPError.offline)
        let second = image(await resolver(offline).resolve(dish, policy: ImagePolicy(allowsOnlineSearch: false)))
        #expect(second?.fileName == first.fileName)
        #expect(offline.requests.isEmpty)
    }

    @Test("Turning online photos off makes no request at all")
    func noNetwork() async {
        let client = StubClient.images()
        #expect(await resolver(client, providers: [StubProvider(result: .success([candidate("Pulpo")]))]).resolve(query("Pulpo a la gallega"), policy: ImagePolicy(allowsOnlineSearch: false)) == .unavailable)
        #expect(client.requests.isEmpty)
    }

    // MARK: Concurrency

    @Test("The same dish asked for many times is downloaded once")
    func deduplication() async {
        let client = StubClient { request in
            try await Task.sleep(for: .milliseconds(80))
            return StubClient.response(TestPixels.jpeg, for: request)
        }
        let resolver = resolver(client)
        let dish = query("Pulpo a la gallega")
        let found = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<12 { group.addTask { if case .found = await resolver.resolve(dish, policy: ImagePolicy()) { true } else { false } } }
            return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        #expect(found == 12)
        #expect(client.requests.count == 1)
    }

    @Test("Cancelling one waiter keeps the work alive for the others; cancelling all stops it")
    func cancellation() async throws {
        let cancelled = Mutex(false)
        let client = StubClient { request in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { cancelled.withLock { $0 = true }; throw error }
            return StubClient.response(TestPixels.jpeg, for: request)
        }
        let resolver = resolver(client)
        let dish = query("Pulpo a la gallega")
        let first = Task { await resolver.resolve(dish, policy: ImagePolicy()) }
        let second = Task { await resolver.resolve(dish, policy: ImagePolicy()) }
        try await Task.sleep(for: .milliseconds(60))
        first.cancel()
        #expect(image(await second.value) != nil)
        #expect(!cancelled.withLock { $0 })

        let other = Task { await resolver.resolve(query("Gazpacho andaluz"), policy: ImagePolicy()) }
        try await Task.sleep(for: .milliseconds(60))
        other.cancel()
        #expect(await other.value == .failed)
        #expect(cancelled.withLock { $0 })
        #expect(image(await resolver.resolve(query("Gazpacho andaluz"), policy: ImagePolicy())) != nil)
    }

    // MARK: Matching

    @Test("Titles are judged on the dish, not on shared words")
    func scoring() {
        func score(_ title: String, _ name: String) -> Double { CandidateScorer.score(candidate(title), for: DishImageQuery(name: name, languageCode: "es")) }
        #expect(score("Zarangollo murciano", "Zarangollo murciano") > 0.85)
        #expect(score("Salsa de tomate", "Atún con tomate") < CandidateScorer.minimumScore)
        #expect(score("Mercado de Zarangollo mapa", "Zarangollo") < CandidateScorer.minimumScore)
        #expect(score("Logo", "Lubina a la sal") == 0)
        var tiny = candidate("Zarangollo"); tiny.width = 200
        #expect(CandidateScorer.score(tiny, for: DishImageQuery(name: "Zarangollo")) == 0)
    }

    @Test("Only licences that allow commercial reuse are accepted", arguments: [
        ("CC BY-SA 4.0", true), ("CC BY 2.0", true), ("CC0", true), ("Public domain", true),
        ("CC BY-NC 2.0", false), ("CC BY-ND 4.0", false), ("CC BY-NC-SA 3.0", false), ("Fair use", false), ("All rights reserved", false), ("", false),
    ])
    func licences(license: String, reusable: Bool) {
        #expect(ImageLicense.isReusable(license) == reusable)
    }

    // MARK: Providers

    @Test("Wikimedia answers are decoded with author and licence, and restricted files are dropped")
    func wikimedia() async throws {
        let client = StubClient { request in
            let host = request.url!.host()!
            let json = host.hasSuffix("wikipedia.org")
                ? #"{"query":{"redirects":[{"from":"Zarangollo murciano","to":"Zarangollo"}],"pages":[{"title":"Zarangollo","pageimage":"Zarangollo_plato.jpg","description":"plato de Murcia"},{"title":"Otro","pageimage":"Restringido.jpg"}]}}"#
                : #"{"query":{"pages":[{"title":"File:Zarangollo plato.jpg","imageinfo":[{"url":"https://upload.wikimedia.org/z.jpg","thumburl":"https://upload.wikimedia.org/960px-z.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:Z.jpg","width":3000,"height":2000,"mime":"image/jpeg","extmetadata":{"LicenseShortName":{"value":"CC BY-SA 4.0"},"Artist":{"value":"<a href=\"//x\">Ana &amp; Co</a>"},"LicenseUrl":{"value":"https://creativecommons.org/licenses/by-sa/4.0"}}}]},{"title":"File:Restringido.jpg","imageinfo":[{"url":"https://upload.wikimedia.org/r.jpg","descriptionurl":"https://commons.wikimedia.org/wiki/File:R.jpg","width":3000,"height":2000,"mime":"image/jpeg","extmetadata":{"LicenseShortName":{"value":"Fair use"}}}]}]}}"#
            return StubClient.response(Data(json.utf8), type: "application/json", for: request)
        }
        let found = try await WikimediaProvider(client: client).candidates(for: DishImageQuery(name: "Zarangollo murciano", languageCode: "es"))
        #expect(found.count == 1)
        #expect(found.first?.author == "Ana & Co")
        #expect(found.first?.license == "CC BY-SA 4.0")
        #expect(found.first.map { CandidateScorer.score($0, for: DishImageQuery(name: "Zarangollo murciano", languageCode: "es")) } ?? 0 > 0.8)
    }

    @Test("An overloaded service means try again, not that the dish has no photograph")
    func overloadedWikimedia() async {
        let client = StubClient { request in
            let url = request.url!
            let isTitleLookup = url.host() == "es.wikipedia.org" && !url.query()!.contains("gsrsearch")
            let json = isTitleLookup
                ? #"{"query":{"pages":[{"title":"Hellín","pageimage":"Plaza.jpg","description":"municipio de España"}]}}"#
                : #"{"error":{"code":"cirrussearch-too-busy-error","info":"Search is currently too busy."}}"#
            return StubClient.response(Data(json.utf8), type: "application/json", for: request)
        }
        await #expect(throws: HTTPError.rateLimited(retryAfter: nil)) {
            try await WikimediaProvider(client: client).candidates(for: DishImageQuery(name: "Zarangollo murciano", languageCode: "es"))
        }
    }

    @Test("A host that asks for a long pause does not leave dishes waiting")
    func longPause() async {
        let gate = HostGate()
        await gate.coolDown("example.org", for: 60)
        await #expect(throws: HTTPError.self) { try await gate.enter("example.org") }
    }

    @Test("Openverse results keep provenance, and an exhausted quota stops further calls")
    func openverse() async throws {
        let json = #"{"results":[{"title":"Zarangollo","url":"https://live.example/z.jpg","creator":"Luis","license":"by","license_version":"2.0","provider":"flickr","foreign_landing_url":"https://flickr.example/1","width":1024,"height":768},{"title":"Zarangollo","url":"https://live.example/n.jpg","license":"by-nc","license_version":"2.0"}]}"#
        let ok = StubClient { StubClient.response(Data(json.utf8), type: "application/json", for: $0) }
        let results = try await OpenverseProvider(client: ok).candidates(for: DishImageQuery(name: "Zarangollo"))
        #expect(results.map(\.license) == ["CC BY 2.0"])
        #expect(results.first?.author == "Luis")

        let limited = StubClient.failing(HTTPError.rateLimited(retryAfter: 600))
        let provider = OpenverseProvider(client: limited)
        _ = try await provider.candidates(for: DishImageQuery(name: "Uno"))
        _ = try await provider.candidates(for: DishImageQuery(name: "Dos"))
        #expect(limited.requests.count == 1)
    }

    @Test("The generation request holds only facts from the menu")
    func generationPayload() async throws {
        let client = StubClient { StubClient.response(TestPixels.jpeg, headers: ["X-Image-Provider": "Model X"], for: $0) }
        let made = try await BackendImageGenerator(client: client, baseURL: URL(string: "https://api.example")!).generate(for: query("Pulpo a la gallega", details: "Pulpo, pimentón y patata"))
        #expect(made.provider == "Model X")
        let request = try #require(client.requests.first)
        #expect(request.url?.absoluteString == "https://api.example/v1/dish-images")
        let payload = try JSONDecoder().decode(BackendImageGenerator.Payload.self, from: try #require(request.httpBody))
        #expect(payload.ingredients == ["Pulpo", "pimentón", "patata"])
        #expect(request.allHTTPHeaderFields?.keys.contains("Authorization") == false)
    }

    // MARK: Store

    @Test("The store reports its size and empties completely")
    func store() async throws {
        let store = ImageStore(directory: folder)
        let image = try #require(PageImage.decode(TestPixels.jpeg))
        let name = try await store.save(image, key: "Ñoquis / ../ raros")
        #expect(!name.contains("/") && store.contains(name))
        #expect(await store.totalBytes() > 0)
        await store.removeAll()
        #expect(await store.totalBytes() == 0 && !store.contains(name))
    }
}
