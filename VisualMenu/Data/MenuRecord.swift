import Foundation
import MenuCore
import SwiftData

/// How a menu got into the app.
nonisolated enum MenuOrigin: String, Codable {
    case camera, photos, pdf, web, sample
}

nonisolated struct SectionInfo: Codable, Hashable, Identifiable {
    var id: UUID
    /// `nil` when the menu lists dishes without a heading.
    var title: String?
    var note: String?

    var isBeverages: Bool { title.map(MenuText.isBeverageSection) ?? false }
}

/// A saved menu.
@Model
final class MenuRecord {
    @Attribute(.unique) var id: UUID
    /// Scans of the same menu share a series, newest first.
    var seriesID: UUID
    /// Name chosen by the person using the app.
    var customTitle: String?
    /// Name read from the menu.
    var restaurantName: String?
    /// True only when the restaurant's own site supplied the name.
    var restaurantNameIsConfirmed: Bool
    var createdAt: Date
    var openedAt: Date
    var originValue: String
    var sourceURL: URL?
    var languageCode: String?
    var currencyCode: String?
    var dateText: String?
    var footnotes: [String]
    /// Dishes deleted by hand, so scanning a page again does not bring them back.
    var removedKeys: [String]
    private var sectionsData: Data
    private var cuisineData: Data
    /// Recognised text, kept so pages can be added or scanned again.
    @Attribute(.externalStorage) private var pagesData: Data
    @Relationship(deleteRule: .cascade, inverse: \DishRecord.menu) var dishes: [DishRecord]

    init(origin: MenuOrigin, sourceURL: URL? = nil, now: Date = .now) {
        let id = UUID()
        self.id = id
        seriesID = id
        restaurantNameIsConfirmed = false
        createdAt = now
        openedAt = now
        originValue = origin.rawValue
        self.sourceURL = sourceURL
        footnotes = []
        removedKeys = []
        sectionsData = Data()
        cuisineData = Data()
        pagesData = Data()
        dishes = []
    }

    var origin: MenuOrigin { MenuOrigin(rawValue: originValue) ?? .photos }

    var sections: [SectionInfo] {
        get { Stored.decode(sectionsData) ?? [] }
        set { sectionsData = Stored.encode(newValue) }
    }

    var cuisineWeights: [String: Double] {
        get { Stored.decode(cuisineData) ?? [:] }
        set { cuisineData = Stored.encode(newValue) }
    }

    var pages: [RecognizedPage] {
        get { Stored.decode(pagesData) ?? [] }
        set { pagesData = Stored.encode(newValue) }
    }

    var context: MenuContext { MenuContext(languageCode: languageCode, currencyCode: currencyCode, cuisineWeights: cuisineWeights) }

    /// Best available name, or `nil` when the menu does not say.
    var name: String? { customTitle ?? restaurantName.map(MenuText.display) }

    func dishes(in section: SectionInfo) -> [DishRecord] {
        dishes.filter { $0.sectionID == section.id }.sorted { $0.order < $1.order }
    }
}

/// A saved dish. Text fields hold what the menu says, including corrections made by hand.
@Model
final class DishRecord {
    @Attribute(.unique) var id: UUID
    var menu: MenuRecord?
    var sectionID: UUID
    var order: Int
    var name: String
    /// Name as first recognised, used to reapply corrections on later scans.
    var recognizedName: String
    var details: String?
    var priceNote: String?
    var favoritedAt: Date?
    var isEdited: Bool
    private var pricesData: Data
    private var factsData: Data
    private var imageData: Data?
    private var explanationData: Data?
    var translatedDetails: String?
    var translationLanguage: String?
    var restaurantImageURL: URL?

    /// Smaller facts stored together because they are always read together.
    nonisolated struct Facts: Codable, Hashable {
        var dietaryMarks: [DietaryMark] = []
        var allergens: [Allergen] = []
        var unexplainedCodes: [String] = []
        var reviewReasons: Set<ReviewReason> = []
        var region: PageRegion?
    }

    init(_ dish: ParsedDish, sectionID: UUID, order: Int) {
        id = UUID()
        self.sectionID = sectionID
        self.order = order
        name = dish.name
        recognizedName = dish.name
        details = dish.details
        priceNote = dish.priceNote
        isEdited = false
        restaurantImageURL = dish.restaurantImageURL
        pricesData = Stored.encode(dish.prices)
        factsData = Stored.encode(Facts(dish))
    }

    var prices: [Price] {
        get { Stored.decode(pricesData) ?? [] }
        set { pricesData = Stored.encode(newValue) }
    }

    var facts: Facts {
        get { Stored.decode(factsData) ?? Facts() }
        set { factsData = Stored.encode(newValue) }
    }

    var image: DishImage? {
        get { imageData.flatMap(Stored.decode) }
        set { imageData = newValue.map(Stored.encode) }
    }

    /// Explanations are kept per language so switching the device language does not show the wrong one.
    var explanations: [String: DishExplanation] {
        get { explanationData.flatMap(Stored.decode) ?? [:] }
        set { explanationData = Stored.encode(newValue) }
    }

    var isFavorite: Bool {
        get { favoritedAt != nil }
        set { favoritedAt = newValue ? favoritedAt ?? .now : nil }
    }

    /// Sentence-case version of names printed in capitals.
    var displayName: String { MenuText.display(name) }
    /// The description without shouting, when the menu prints everything in capitals.
    var displayDetails: String? { details.map(MenuText.display) }
    var needsReview: Bool { !facts.reviewReasons.isEmpty }
}

nonisolated extension DishRecord.Facts {
    init(_ dish: ParsedDish) {
        self.init(dietaryMarks: dish.dietaryMarks, allergens: dish.allergens, unexplainedCodes: dish.unexplainedCodes, reviewReasons: dish.reviewReasons, region: dish.region)
    }
}

/// A name fixed by hand, applied again when the same misreading shows up in another scan.
@Model
final class CorrectionRecord {
    @Attribute(.unique) var recognizedKey: String
    var correctedName: String
    var updatedAt: Date

    init(recognizedKey: String, correctedName: String) {
        self.recognizedKey = recognizedKey
        self.correctedName = correctedName
        updatedAt = .now
    }
}

nonisolated private enum Stored {
    static func encode(_ value: some Encodable) -> Data { (try? JSONEncoder().encode(value)) ?? Data() }
    static func decode<T: Decodable>(_ data: Data) -> T? { data.isEmpty ? nil : try? JSONDecoder().decode(T.self, from: data) }
}
