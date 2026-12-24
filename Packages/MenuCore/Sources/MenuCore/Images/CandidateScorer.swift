import Foundation

/// Judges whether a found picture plausibly shows the dish on the menu.
public enum CandidateScorer {
    /// Pictures scoring lower are not shown; a clear placeholder is better than a wrong plate.
    public static let minimumScore = 0.62

    public static func score(_ candidate: ImageCandidate, for query: DishImageQuery) -> Double {
        score(candidate, name: query.name, details: query.details, languageCode: query.languageCode)
    }

    private static func score(_ candidate: ImageCandidate, name: String, details: String?, languageCode: String?) -> Double {
        let dish = DishName(name)
        guard !dish.core.isEmpty else { return 0 }
        if let width = candidate.width, width < 480 { return 0 }

        let titleTokens = TextNormalizer.contentTokens(candidate.title.replacing(/\.(jpe?g|png|webp|tiff?)$/.ignoresCase(), with: ""))
        let titleStems = titleTokens.map(TextNormalizer.stem)
        let keywordStems = Set(candidate.keywords.flatMap { TextNormalizer.contentTokens($0) }.map(TextNormalizer.stem))

        func strength(_ stem: String) -> Double {
            if titleStems.contains(where: { DishIdentifier.isSameWord($0, stem) }) { return 1 }
            return keywordStems.contains(stem) ? 0.7 : 0
        }

        // The head of the dish must be named; "salsa de tomate" is not a photo of "atún con tomate".
        let head = max(strength(dish.core.first!), strength(dish.core.last!) * (languageCode == "en" ? 1 : 0.6))
        guard head >= 0.6 else { return 0 }

        let coreRecall = dish.core.map(strength).reduce(0, +) / Double(dish.core.count)
        let garnishRecall = dish.garnish.isEmpty ? 1 : dish.garnish.map(strength).reduce(0, +) / Double(dish.garnish.count)
        let known = Set(dish.all + (details.map { TextNormalizer.contentTokens($0).map(TextNormalizer.stem) } ?? []))
        // Extra subject words mean the picture is about something more specific or something else.
        let unrelated = titleStems.filter { !known.contains($0) && !$0.contains(where: \.isNumber) && !harmless.contains($0) }
        let precision = titleStems.isEmpty ? 0.5 : 1 - min(0.6, Double(unrelated.count) * 0.12)

        var score = (coreRecall * 0.72 + garnishRecall * 0.08 + precision * 0.2) * candidate.reliability
        if !Set(titleStems).union(keywordStems).isDisjoint(with: misleading) { score *= 0.45 }
        return min(score, 0.95)
    }

    /// Topics that share words with a dish but do not show it on a plate.
    private static let misleading: Set<String> = Set([
        "logo", "map", "mapa", "recipe", "receta", "book", "libro", "market", "mercado", "festival", "fiesta", "factory", "fabrica", "packaging", "can", "lata", "seeds", "semillas", "plant", "planta",
        "tree", "arbol", "farm", "granja", "raw", "crudo", "diagram", "stamp", "museum", "museo", "statue", "monument", "poster", "drawing", "painting", "building", "edificio", "street", "calle", "facade",
        "gastronomia", "cuisine", "history", "historia", "animal", "underwater", "aquarium", "portrait", "politician", "cocinando", "cooking", "preparing", "preparation", "ingredients", "sign", "menu", "carta",
    ].map(TextNormalizer.stem))

    private static let harmless: Set<String> = Set([
        "plato", "dish", "food", "comida", "cocina", "spain", "espana", "madrid", "barcelona", "restaurant", "restaurante", "img", "dsc", "photo", "foto", "lunch", "dinner", "almuerzo", "cena", "delicious", "bar", "cropped", "jpg", "flickr", "wikimedia", "plate", "bowl", "tapas", "tapa",
    ].map(TextNormalizer.stem))
}
