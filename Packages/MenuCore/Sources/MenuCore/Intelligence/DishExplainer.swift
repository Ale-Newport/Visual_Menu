import Foundation

/// General culinary knowledge about a dish. Never a statement about this restaurant's kitchen.
public struct DishExplanation: Codable, Hashable, Sendable {
    public enum Origin: Codable, Hashable, Sendable {
        /// The dish is in the bundled catalogue.
        case catalog(article: URL?)
        /// The dish is unknown, but some of its words are not.
        case glossary
    }

    public var text: String
    public var typicalIngredients: [String]
    public var origin: Origin

    public init(text: String, typicalIngredients: [String], origin: Origin) {
        self.text = text
        self.typicalIngredients = typicalIngredients
        self.origin = origin
    }
}

/// Explains dishes from reviewed text only.
///
/// Apple's on-device language model was tried here and removed: for dishes outside the catalogue it invented
/// ingredients with confidence, calling meagre "beef" and prawns "peas and almonds". That is dangerous next to food.
public enum DishExplainer {
    /// Returns `nil` when nothing certain can be said about the dish.
    public static func explanation(name: String, details: String?, match: DishMatch?, language: String) -> DishExplanation? {
        if let match, !match.isAmbiguous, match.quality != .related {
            return DishExplanation(text: match.dish.summary(in: language), typicalIngredients: match.dish.ingredients(in: language), origin: .catalog(article: match.dish.article))
        }
        let entries = Glossary.shared.entries(in: name, details: details, language: language)
        guard !entries.isEmpty else { return nil }
        let lines = entries.map { "\($0.word.prefix(1).uppercased() + $0.word.dropFirst()): \($0.meaning)" }
        return DishExplanation(text: lines.joined(separator: "\n"), typicalIngredients: [], origin: .glossary)
    }
}
