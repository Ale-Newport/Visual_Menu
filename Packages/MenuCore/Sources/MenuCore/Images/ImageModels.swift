import Foundation

/// Where a dish picture comes from. Shown to people on every photo.
public enum ImageSourceKind: String, Codable, CaseIterable, Sendable {
    /// Published by the restaurant itself and tied to this dish in its own structured data.
    case restaurant
    /// A real photograph of the same or a similar dish, taken elsewhere.
    case representative
    /// Made by an image model.
    case generated
    /// Added by the person using the app.
    case personal
}

/// Everything known about a picture's origin.
public struct DishImage: Codable, Hashable, Sendable {
    public var source: ImageSourceKind
    /// Human-readable provider such as "Wikimedia Commons".
    public var provider: String
    /// File name inside the image store.
    public var fileName: String
    public var remoteURL: URL?
    public var sourcePage: URL?
    public var author: String?
    public var license: String?
    public var licenseURL: URL?
    /// Title of the picture or article that was matched.
    public var subject: String?
    /// Confidence that the picture shows this kind of dish, from 0 to 1.
    public var confidence: Double
    public var retrievedAt: Date

    public init(source: ImageSourceKind, provider: String, fileName: String, remoteURL: URL? = nil, sourcePage: URL? = nil, author: String? = nil, license: String? = nil, licenseURL: URL? = nil, subject: String? = nil, confidence: Double, retrievedAt: Date = .now) {
        self.source = source
        self.provider = provider
        self.fileName = fileName
        self.remoteURL = remoteURL
        self.sourcePage = sourcePage
        self.author = author
        self.license = license
        self.licenseURL = licenseURL
        self.subject = subject
        self.confidence = confidence
        self.retrievedAt = retrievedAt
    }

    public var isRestaurantSpecific: Bool { source == .restaurant }
    public var isGenerated: Bool { source == .generated }
    /// Restaurant photos stay on this device because sharing rights are unknown.
    public var allowsSharing: Bool { source != .restaurant }
    /// Below this the interface says "similar dish" instead of naming a match.
    public var isLooseMatch: Bool { source == .representative && confidence < 0.8 }
}

/// A picture found by a provider that has not been checked or downloaded yet.
public struct ImageCandidate: Hashable, Sendable {
    public var url: URL
    public var provider: String
    public var title: String
    public var keywords: [String]
    public var page: URL?
    public var author: String?
    public var license: String?
    public var licenseURL: URL?
    public var width: Int?
    public var height: Int?
    /// How much the provider's own metadata can be trusted.
    public var reliability: Double

    public init(url: URL, provider: String, title: String, keywords: [String] = [], page: URL? = nil, author: String? = nil, license: String? = nil, licenseURL: URL? = nil, width: Int? = nil, height: Int? = nil, reliability: Double) {
        self.url = url
        self.provider = provider
        self.title = title
        self.keywords = keywords
        self.page = page
        self.author = author
        self.license = license
        self.licenseURL = licenseURL
        self.width = width
        self.height = height
        self.reliability = reliability
    }
}

/// What the image pipeline needs to know about a dish. Nothing here identifies the person or the restaurant.
public struct DishImageQuery: Hashable, Sendable {
    public var name: String
    public var details: String?
    public var languageCode: String?
    public var cuisine: String?
    public var match: DishMatch?
    public var isBeverage: Bool
    public var restaurantImageURL: URL?

    public init(name: String, details: String? = nil, languageCode: String? = nil, cuisine: String? = nil, match: DishMatch? = nil, isBeverage: Bool = false, restaurantImageURL: URL? = nil) {
        self.name = name
        self.details = details
        self.languageCode = languageCode
        self.cuisine = cuisine
        self.match = match
        self.isBeverage = isBeverage
        self.restaurantImageURL = restaurantImageURL
    }

    /// Equivalent dishes share a key so they share one lookup, one download and one generation.
    public var cacheKey: String {
        let parsed = DishName(name)
        let stems = parsed.core.sorted() + ["|"] + parsed.garnish.sorted()
        return stems.joined(separator: "-") + "@" + (match?.dish.id ?? cuisine ?? "any")
    }

    /// The name without marketing words or accompaniments, used as a search phrase.
    public var searchPhrase: String {
        let tokens = TextNormalizer.tokens(name)
        let markers: Set<String> = ["con", "with", "acompanado", "acompanada", "served", "avec", "mit"]
        let core = Array(tokens.prefix { !markers.contains($0) }).filter { !TextNormalizer.marketing.contains($0) && Int($0) == nil }
        return (core.isEmpty ? tokens : core).joined(separator: " ")
    }
}

/// Finds pictures of a dish in one place.
public protocol DishImageProvider: Sendable {
    var name: String { get }
    func candidates(for query: DishImageQuery) async throws -> [ImageCandidate]
}

public struct GeneratedImage: Sendable {
    public var data: Data
    public var provider: String

    public init(data: Data, provider: String) {
        self.data = data
        self.provider = provider
    }
}

/// Creates a picture of a dish when no photograph exists.
public protocol DishImageGenerator: Sendable {
    func generate(for query: DishImageQuery) async throws -> GeneratedImage
}
