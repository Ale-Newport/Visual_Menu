import MenuCore
import SwiftUI

/// Wording for where a picture comes from.
struct SourcePresentation: Equatable {
    var kind: ImageSourceKind
    var isLoose = false

    init(_ image: DishImage) {
        kind = image.source
        isLoose = image.isLooseMatch
    }

    var symbol: String {
        switch kind {
        case .restaurant: "checkmark.seal.fill"
        case .representative: "photo"
        case .generated: "sparkles"
        case .personal: "person.crop.square"
        }
    }

    /// Fits on a small card.
    var shortTitle: LocalizedStringResource {
        switch kind {
        case .restaurant: "Restaurant"
        case .representative: isLoose ? "Similar" : "Example"
        case .generated: "AI image"
        case .personal: "Yours"
        }
    }

    var title: LocalizedStringResource {
        switch kind {
        case .restaurant: "Restaurant’s photo"
        case .representative: isLoose ? "Photo of a similar dish" : "Example photo"
        case .generated: "AI-generated illustration"
        case .personal: "Your photo"
        }
    }

    var notice: LocalizedStringResource {
        switch kind {
        case .restaurant: "Published by the restaurant for this dish."
        case .representative: isLoose ? "Shows a similar dish, not this one. The restaurant’s version may look quite different." : "Shows this kind of dish, not this restaurant’s plate. Yours may look different."
        case .generated: "Made by an image model to give you an idea. It is not a photo, and the real dish may look different."
        case .personal: "Added by you."
        }
    }
}

extension DietaryMark {
    var title: LocalizedStringResource {
        switch self {
        case .vegetarian: "Vegetarian"
        case .vegan: "Vegan"
        case .glutenFree: "Gluten-free"
        case .dairyFree: "Dairy-free"
        case .spicy: "Spicy"
        case .halal: "Halal"
        case .kosher: "Kosher"
        case .organic: "Organic"
        }
    }

    var symbol: String {
        switch self {
        case .vegetarian, .vegan: "leaf"
        case .glutenFree: "laurel.leading"
        case .dairyFree: "drop"
        case .spicy: "flame"
        case .halal, .kosher: "checkmark.circle"
        case .organic: "tree"
        }
    }
}

extension Allergen {
    var title: LocalizedStringResource {
        switch self {
        case .gluten: "Gluten"
        case .crustaceans: "Crustaceans"
        case .eggs: "Eggs"
        case .fish: "Fish"
        case .peanuts: "Peanuts"
        case .soy: "Soy"
        case .milk: "Milk"
        case .nuts: "Nuts"
        case .celery: "Celery"
        case .mustard: "Mustard"
        case .sesame: "Sesame"
        case .sulphites: "Sulphites"
        case .lupin: "Lupin"
        case .molluscs: "Molluscs"
        }
    }
}

extension ReviewReason {
    var title: LocalizedStringResource {
        switch self {
        case .lowTextConfidence: "The text was hard to read"
        case .uncertainPrice: "The price was hard to read"
        case .missingPrice: "No price was found"
        case .possibleDuplicate: "This may be the same dish twice"
        }
    }
}

@MainActor extension MenuRecord {
    var displayTitle: String { name ?? String(localized: "Menu without a name") }
}

@MainActor extension DishRecord {
    /// Every printed price, for example "½ ración 6 € · Ración 11 €".
    var priceText: String? {
        let prices = prices
        if prices.isEmpty { return priceNote }
        return prices.map { price in [price.label, price.formatted()].compactMap { $0 }.joined(separator: " ") }.joined(separator: " · ")
    }

    /// Short form for cards: the only price, or the lowest one marked as such.
    var shortPriceText: String? {
        let prices = prices
        guard let lowest = prices.min(by: { $0.amount < $1.amount }) else { return priceNote }
        return prices.count == 1 ? lowest.formatted() : String(localized: "from \(lowest.formatted())", comment: "Lowest of several prices of a dish")
    }

    var accessibilitySummary: Text {
        var parts = [displayName]
        if let price = priceText { parts.append(price) }
        if let details { parts.append(details) }
        for mark in facts.dietaryMarks { parts.append(String(localized: mark.title)) }
        if let image { parts.append(String(localized: SourcePresentation(image).title)) }
        return Text(verbatim: parts.joined(separator: ", "))
    }
}
