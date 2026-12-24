import Foundation

/// A freely licensed photograph with everything needed to credit it.
public struct LicensedPhoto: Codable, Hashable, Sendable {
    public var url: URL
    public var page: URL
    public var author: String?
    public var license: String
    public var licenseURL: URL?
}

/// Curated culinary knowledge about a widely served dish.
public struct CatalogDish: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var names: [String]
    public var cuisine: String
    public var summary: [String: String]
    public var ingredients: [String: [String]]
    public var article: URL?
    public var image: LicensedPhoto?

    /// Text in the requested language, falling back to English.
    public func summary(in language: String) -> String { summary[language] ?? summary["en"] ?? "" }
    public func ingredients(in language: String) -> [String] { ingredients[language] ?? ingredients["en"] ?? [] }
}

/// The bundled dish catalogue. Works offline and is the first stop when matching a name to a photograph.
public final class DishCatalog: Sendable {
    public static let shared = DishCatalog()

    public let dishes: [CatalogDish]
    let entries: [Entry]

    struct Entry: Sendable {
        var dishIndex: Int
        var alias: String
        var stems: [String]
    }

    public init(dishes: [CatalogDish]) {
        self.dishes = dishes
        entries = dishes.enumerated().flatMap { index, dish in
            dish.names.map { Entry(dishIndex: index, alias: $0, stems: DishName.stems(of: $0)) }
        }.filter { !$0.stems.isEmpty }
    }

    public convenience init() {
        guard let url = Bundle.module.url(forResource: "dishes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dishes = try? JSONDecoder().decode([CatalogDish].self, from: data)
        else {
            assertionFailure("dishes.json is missing or malformed")
            self.init(dishes: [])
            return
        }
        self.init(dishes: dishes)
    }

    public func dish(id: String) -> CatalogDish? { dishes.first { $0.id == id } }
}

/// A dish name split into what the dish is and what comes with it.
public struct DishName: Hashable, Sendable {
    /// Meaningful stems before the first "con", "with", "y"…
    public var core: [String]
    /// Stems describing accompaniments.
    public var garnish: [String]
    public var all: [String] { core + garnish }

    private static let garnishMarkers: Set<String> = ["con", "with", "and", "y", "e", "in", "en", "sobre", "over", "mit", "avec", "et", "und", "com", "amb", "served", "topped", "acompanado", "acompanada", "su", "sus"]

    public init(_ name: String) {
        var core: [String] = [], garnish: [String] = []
        var isGarnish = false
        for token in TextNormalizer.tokens(name) {
            if Self.garnishMarkers.contains(token) {
                if !core.isEmpty { isGarnish = true }
                continue
            }
            guard TextNormalizer.contentTokens(token) == [token] else { continue }
            let stem = TextNormalizer.stem(token)
            if isGarnish { garnish.append(stem) } else { core.append(stem) }
        }
        self.core = core
        self.garnish = garnish
    }

    static func stems(of name: String) -> [String] {
        let stems = DishName(name).all
        if !stems.isEmpty { return stems }
        return TextNormalizer.tokens(name).filter { !TextNormalizer.stopwords.contains($0) }.map(TextNormalizer.stem)
    }
}
