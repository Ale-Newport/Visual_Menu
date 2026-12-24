import Foundation

/// What a menu as a whole says about its cuisine, used to settle dishes that share a name.
public struct MenuContext: Hashable, Sendable {
    public var languageCode: String?
    public var currencyCode: String?
    /// Evidence per cuisine gathered from unambiguous dishes and printed hints.
    public var cuisineWeights: [String: Double]

    public init(languageCode: String? = nil, currencyCode: String? = nil, cuisineWeights: [String: Double] = [:]) {
        self.languageCode = languageCode
        self.currencyCode = currencyCode
        self.cuisineWeights = cuisineWeights
    }

    /// The most supported cuisine, when the evidence is clear enough to mention.
    public var dominantCuisine: String? {
        let total = cuisineWeights.values.reduce(0, +)
        guard total >= 2, let top = cuisineWeights.max(by: { $0.value < $1.value }), top.value / total > 0.4 else { return nil }
        return top.key
    }
}

public struct DishMatch: Hashable, Sendable {
    public enum Quality: String, Codable, Sendable {
        /// The menu names this very dish.
        case exact
        /// The same dish with a different garnish or qualifier.
        case close
        /// The same kind of dish; details may differ.
        case related
    }

    public var dish: CatalogDish
    public var score: Double
    public var quality: Quality
    /// Another dish shares this name and nothing on the menu settles which one is meant.
    public var isAmbiguous: Bool
}

/// Matches menu names against the catalogue with culinary common sense.
public struct DishIdentifier: Sendable {
    public let catalog: DishCatalog

    public init(catalog: DishCatalog = .shared) {
        self.catalog = catalog
    }

    // MARK: Context

    private static let printedHints: [(pattern: String, cuisine: String, weight: Double)] = [
        (#"\bigic\b"#, "canarian", 4), (#"canari[ao]s?\b"#, "canarian", 3), (#"\b(tenerife|lanzarote|fuerteventura|gran canaria|la gomera|la palma|guachinche|gofio)\b"#, "canarian", 3),
        (#"\bcub(a|an|ano|ana|anos)\b|\b(la )?habana\b|\bhavana\b"#, "cuban", 3), (#"\b(tostones|yuca|moros y cristianos|congri)\b"#, "cuban", 2),
        (#"\bmexic(o|an|ano|ana)\b|\b(cantina|taqueria|jalapeno|totopos)\b"#, "mexican", 3),
        (#"\b(trattoria|ristorante|osteria|pizzeria)\b"#, "italian", 3), (#"\b(sushi|izakaya|nigiri)\b"#, "japanese", 2),
        (#"\b(taberna|taperia|tapas|raciones|meson|asador)\b"#, "spanish", 2),
    ]

    public func context(for menu: ParsedMenu) -> MenuContext {
        var weights: [String: Double] = [:]
        let text = TextNormalizer.fold(([menu.restaurantName] + menu.footnotes + menu.sections.map(\.title) + menu.dishes.flatMap { [$0.name, $0.details] }).compactMap { $0 }.joined(separator: " "))
        for hint in Self.printedHints where text.range(of: hint.pattern, options: .regularExpression) != nil {
            weights[hint.cuisine, default: 0] += hint.weight
        }
        let base = MenuContext(languageCode: menu.languageCode, currencyCode: menu.currencyCode)
        for dish in menu.dishes {
            if let match = match(name: dish.name, details: dish.details, context: base), !match.isAmbiguous, match.quality != .related {
                weights[match.dish.cuisine, default: 0] += 1
            }
        }
        return MenuContext(languageCode: menu.languageCode, currencyCode: menu.currencyCode, cuisineWeights: weights)
    }

    // MARK: Matching

    /// Matches below this score are too loose to show a photograph for.
    public static let minimumScore = 0.55

    public func match(name: String, details: String? = nil, context: MenuContext = MenuContext()) -> DishMatch? {
        let query = DishName(name)
        guard !query.core.isEmpty else { return nil }
        let detailStems = Set(details.map { TextNormalizer.contentTokens($0).map(TextNormalizer.stem) } ?? [])
        let foldedName = TextNormalizer.fold(name)

        var best: [Int: (score: Double, quality: DishMatch.Quality)] = [:]
        for entry in catalog.entries {
            guard let result = score(entry, query: query, foldedName: foldedName, languageCode: context.languageCode) else { continue }
            if result.score > best[entry.dishIndex]?.score ?? 0 { best[entry.dishIndex] = result }
        }
        guard let top = best.values.map(\.score).max(), top >= Self.minimumScore else { return nil }

        // Dishes sharing a name ("ropa vieja") are separated by the menu's cuisine and the description.
        let contenders = best.filter { $0.value.score >= top - 0.02 }.map { index, result in
            let dish = catalog.dishes[index]
            let ingredientStems = Set(dish.ingredients.values.flatMap { $0 }.flatMap { TextNormalizer.contentTokens($0).map(TextNormalizer.stem) })
            let evidence = (context.cuisineWeights[dish.cuisine] ?? 0) + Double(detailStems.intersection(ingredientStems).count)
            return (dish: dish, result: result, evidence: evidence, index: index)
        }.sorted { ($0.evidence, -Double($0.index)) > ($1.evidence, -Double($1.index)) }
        guard let winner = contenders.first else { return nil }

        let runnerUp = contenders.dropFirst().first
        let isAmbiguous = runnerUp.map { $0.dish.cuisine != winner.dish.cuisine && $0.evidence >= winner.evidence } ?? false
        var score = winner.result.score
        if isAmbiguous { score = min(score, 0.6) }
        return DishMatch(dish: winner.dish, score: score, quality: isAmbiguous ? .related : winner.result.quality, isAmbiguous: isAmbiguous)
    }

    private func score(_ entry: DishCatalog.Entry, query: DishName, foldedName: String, languageCode: String?) -> (score: Double, quality: DishMatch.Quality)? {
        var matched = Set<Int>()
        let queryStems = query.all
        for stem in entry.stems {
            guard let index = queryStems.indices.first(where: { !matched.contains($0) && Self.isSameWord(queryStems[$0], stem) }) else { return nil }
            matched.insert(index)
        }
        if TextNormalizer.fold(entry.alias) == foldedName { return (1, .exact) }

        let coreCount = query.core.count
        let coreMatched = matched.count { $0 < coreCount }
        guard coreMatched > 0 else { return nil }

        // "Pizza carbonara" is a pizza and "chicken burger" is a burger: the head word has to match.
        let coversFirst = matched.contains(0), coversLast = matched.contains(coreCount - 1)
        let isEnglish = languageCode == "en"
        guard isEnglish ? coversLast || coversFirst && coreMatched >= 2 : coversFirst || coversLast && coreMatched >= 2 else { return nil }

        let dish = catalog.dishes[entry.dishIndex]
        let leftovers = query.core.enumerated().filter { !matched.contains($0.offset) }.map(\.element)
        let garnishMissed = query.garnish.count - matched.count { $0 >= coreCount }
        if leftovers.isEmpty {
            return garnishMissed == 0 ? (0.97, .exact) : (max(0.8, 0.94 - 0.03 * Double(garnishMissed)), .close)
        }

        let substantive = leftovers.filter { !Self.neutralQualifiers.contains($0) }
        if substantive.isEmpty { return (0.88, .close) }

        let named = Set(substantive.compactMap { Self.mainIngredients[$0] })
        if !named.isEmpty {
            let typical = Set((dish.ingredients["en"] ?? []).flatMap { TextNormalizer.tokens($0) }.compactMap { Self.mainIngredients[TextNormalizer.stem($0)] })
            if named.isSubset(of: typical) { return (0.82, .close) }
            // The filling changes but the dish looks the same from outside.
            if Self.shapeDefined.contains(dish.id) { return (0.7, .related) }
            if !typical.isEmpty || named.contains("vegetable") { return nil }
        }
        let coverage = Double(coreMatched) / Double(coreCount)
        return (0.38 + 0.36 * coverage, .related)
    }

    static func isSameWord(_ lhs: String, _ rhs: String) -> Bool {
        if lhs == rhs { return true }
        // Tolerate a single misread letter in longer words.
        guard min(lhs.count, rhs.count) >= 6, abs(lhs.count - rhs.count) <= 1, lhs.first == rhs.first else { return false }
        return TextNormalizer.similarity(lhs, rhs) >= 0.85
    }

    /// Qualifiers that do not change what the plate looks like.
    private static let neutralQualifiers: Set<String> = Set([
        "iberico", "iberica", "bellota", "crujiente", "crispy", "tierno", "grande", "pequeno", "mini", "doble", "double", "canario", "canaria", "espanol", "espanola", "valenciano", "valenciana",
        "madrileno", "madrilena", "andaluz", "andaluza", "gallego", "gallega", "vasco", "vasca", "asturiano", "asturiana", "italiano", "italiana", "italian", "mexicano", "mexicana", "mexican", "japones", "japonesa", "japanese", "thai", "tailandes",
        "salvaje", "wild", "dia", "day", "temporada", "seasonal", "ecologico", "organic", "premium", "extra", "clasico", "classic", "receta", "recipe", "plato", "plate", "bowl", "racion", "portion", "caliente", "hot", "frio", "cold", "slow", "cooked",
        "roasted", "asado", "asada", "grilled", "braised", "estofado", "guisado", "creamy", "cremoso", "cremosa", "picante", "spicy", "suave", "gran", "vaca", "angus", "madurado", "gallina", "corral", "free", "range",
    ].map(TextNormalizer.stem))

    /// Main ingredients that change the look of a dish, grouped by kind.
    private static let mainIngredients: [String: String] = {
        let groups: [String: [String]] = [
            "chicken": ["pollo", "chicken", "poulet", "gallina"], "beef": ["ternera", "beef", "buey", "vaca", "res", "manzo", "boeuf", "steak"], "pork": ["cerdo", "pork", "jamon", "ham", "bacon", "chorizo", "panceta", "cochinita"],
            "lamb": ["cordero", "lamb", "agneau"], "duck": ["pato", "duck", "canard"], "rabbit": ["conejo", "rabbit"], "prawn": ["gamba", "langostino", "camaron", "prawn", "shrimp", "carabinero", "marisco", "seafood"],
            "fish": ["bacalao", "cod", "salmon", "atun", "tuna", "merluza", "hake", "pescado", "fish", "lubina", "bonito", "anchoa", "sardina", "rape", "monkfish"], "squid": ["calamar", "squid", "sepia", "chipiron"], "octopus": ["pulpo", "octopus"],
            "lobster": ["bogavante", "langosta", "lobster"], "mussel": ["mejillon", "mussel", "almeja", "clam", "vieira", "scallop"], "mushroom": ["seta", "champinon", "mushroom", "boletus", "hongo", "trufa", "truffle", "funghi"],
            "vegetable": ["verdura", "vegetal", "vegetable", "vegetariana", "vegetariano", "vegetarian", "vegana", "vegano", "vegan", "espinaca", "spinach", "calabaza", "pumpkin", "calabacin", "berenjena", "aubergine", "eggplant", "veggie", "tofu"],
            "cheese": ["queso", "cheese", "formaggi", "mozzarella", "burrata"], "chocolate": ["chocolate"],
        ]
        var result: [String: String] = [:]
        for (group, words) in groups { for word in words { result[TextNormalizer.stem(word)] = group } }
        return result
    }()

    private static let shapeDefined: Set<String> = [
        "croquetas", "empanadas-argentinas", "empanada-gallega", "tacos", "burrito", "quesadilla", "enchiladas", "fajitas", "gyoza", "dim-sum", "samosa", "ravioli", "maki", "nigiri", "sashimi", "bao", "rollitos-primavera", "arepas", "pakora", "tempura", "spring-rolls", "crepes", "ramen", "yakisoba", "udon", "chow-mein", "pad-thai", "arroz-frito", "curry-verde", "curry-rojo", "biryani", "calzone", "gelato", "mochi", "couscous", "tagine",
    ]
}
