import CoreGraphics
import Foundation

/// A price exactly as the menu stated it. Amounts are never inferred.
public struct Price: Codable, Hashable, Sendable {
    public var amount: Decimal
    /// ISO 4217 code, when the menu makes it unambiguous.
    public var currencyCode: String?
    /// Symbol printed on the menu when it does not map to a single currency (for example "$").
    public var symbol: String?
    /// Portion or size this price applies to, such as "½ ración" or "Copa".
    public var label: String?

    public init(amount: Decimal, currencyCode: String? = nil, symbol: String? = nil, label: String? = nil) {
        self.amount = amount
        self.currencyCode = currencyCode
        self.symbol = symbol
        self.label = label
    }
}

/// Dietary statements printed by the restaurant. Never populated by inference.
public enum DietaryMark: String, Codable, CaseIterable, Sendable {
    case vegetarian, vegan, glutenFree, dairyFree, spicy, halal, kosher, organic
}

/// The fourteen allergens regulated in the EU, used to interpret a menu's own legend.
public enum Allergen: String, Codable, CaseIterable, Sendable {
    case gluten, crustaceans, eggs, fish, peanuts, soy, milk, nuts
    case celery, mustard, sesame, sulphites, lupin, molluscs
}

/// Why a recognised dish deserves a quick look from the person using the app.
public enum ReviewReason: String, Codable, CaseIterable, Sendable {
    case lowTextConfidence
    case uncertainPrice
    case missingPrice
    case possibleDuplicate
}

/// Where on the scanned page something was read, in top-left-origin unit coordinates.
public struct PageRegion: Codable, Hashable, Sendable {
    public var page: Int
    public var rect: CGRect

    public init(page: Int, rect: CGRect) {
        self.page = page
        self.rect = rect
    }

    public func union(_ other: PageRegion) -> PageRegion {
        guard other.page == page else { return self }
        return PageRegion(page: page, rect: rect.union(other.rect))
    }
}

public struct ParsedDish: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var details: String?
    public var prices: [Price]
    /// Text such as "S/M" or "Market price" when the menu gives no amount.
    public var priceNote: String?
    public var dietaryMarks: [DietaryMark]
    /// Allergens decoded through the menu's own legend.
    public var allergens: [Allergen]
    /// Codes printed next to the dish that the menu did not explain.
    public var unexplainedCodes: [String]
    public var confidence: Double
    public var reviewReasons: Set<ReviewReason>
    public var region: PageRegion?
    /// Photo the restaurant itself attached to this dish in structured data.
    public var restaurantImageURL: URL?

    public init(
        id: UUID = UUID(),
        name: String,
        details: String? = nil,
        prices: [Price] = [],
        priceNote: String? = nil,
        dietaryMarks: [DietaryMark] = [],
        allergens: [Allergen] = [],
        unexplainedCodes: [String] = [],
        confidence: Double = 1,
        reviewReasons: Set<ReviewReason> = [],
        region: PageRegion? = nil,
        restaurantImageURL: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.details = details
        self.prices = prices
        self.priceNote = priceNote
        self.dietaryMarks = dietaryMarks
        self.allergens = allergens
        self.unexplainedCodes = unexplainedCodes
        self.confidence = confidence
        self.reviewReasons = reviewReasons
        self.region = region
        self.restaurantImageURL = restaurantImageURL
    }
}

public struct ParsedSection: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// `nil` when the menu lists dishes without a heading.
    public var title: String?
    public var note: String?
    public var dishes: [ParsedDish]

    public init(id: UUID = UUID(), title: String?, note: String? = nil, dishes: [ParsedDish] = []) {
        self.id = id
        self.title = title
        self.note = note
        self.dishes = dishes
    }
}

public struct ParsedMenu: Codable, Hashable, Sendable {
    public var restaurantName: String?
    /// True only when the restaurant itself supplied the name in structured data.
    public var restaurantNameIsConfirmed: Bool
    public var sections: [ParsedSection]
    public var footnotes: [String]
    /// BCP-47 language code of the menu's dominant language.
    public var languageCode: String?
    public var currencyCode: String?
    public var dateText: String?

    public init(
        restaurantName: String? = nil,
        restaurantNameIsConfirmed: Bool = false,
        sections: [ParsedSection] = [],
        footnotes: [String] = [],
        languageCode: String? = nil,
        currencyCode: String? = nil,
        dateText: String? = nil
    ) {
        self.restaurantName = restaurantName
        self.restaurantNameIsConfirmed = restaurantNameIsConfirmed
        self.sections = sections
        self.footnotes = footnotes
        self.languageCode = languageCode
        self.currencyCode = currencyCode
        self.dateText = dateText
    }

    public var dishes: [ParsedDish] { sections.flatMap(\.dishes) }
    public var isEmpty: Bool { sections.allSatisfy(\.dishes.isEmpty) }
}

/// One line of text located on a page. Coordinates use a top-left origin in unit space.
public struct TextLine: Codable, Hashable, Sendable {
    public var text: String
    public var rect: CGRect
    public var confidence: Double
    /// Baseline angle in radians, positive when the line descends to the right.
    public var angle: Double

    public init(text: String, rect: CGRect, confidence: Double = 1, angle: Double = 0) {
        self.text = text
        self.rect = rect
        self.confidence = confidence
        self.angle = angle
    }
}

/// Everything read from a single page.
public struct RecognizedPage: Codable, Hashable, Sendable {
    public var index: Int
    public var lines: [TextLine]
    /// Page width divided by height.
    public var aspectRatio: Double
    public var barcodes: [String]

    public init(index: Int, lines: [TextLine], aspectRatio: Double, barcodes: [String] = []) {
        self.index = index
        self.lines = lines
        self.aspectRatio = aspectRatio
        self.barcodes = barcodes
    }

    public var meanConfidence: Double {
        guard !lines.isEmpty else { return 0 }
        return lines.reduce(0) { $0 + $1.confidence } / Double(lines.count)
    }
}
