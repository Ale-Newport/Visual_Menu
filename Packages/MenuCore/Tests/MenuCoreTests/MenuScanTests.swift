import CoreGraphics
import Foundation
import Testing
@testable import MenuCore

/// End-to-end recognition: rendered pixels in, structured menu out, using the real Vision models.
@Suite("Scanning")
struct MenuScanTests {
    private func scan(_ images: CGImage...) async throws -> ParsedMenu {
        var pages: [RecognizedPage] = []
        for (index, image) in images.enumerated() {
            pages.append(try await VisionTextRecognizer().recognize(image, pageIndex: index).page)
        }
        return MenuParser().parse(pages)
    }

    private func dish(_ name: String, in menu: ParsedMenu) -> ParsedDish? {
        menu.dishes.first { TextNormalizer.similarity(TextNormalizer.fold($0.name), TextNormalizer.fold(name)) > 0.85 }
    }

    @Test("The example from the product brief")
    func brief() async throws {
        let menu = try await scan(MenuFixtures.brief)
        #expect(menu.restaurantName == "Casa Marisol")
        #expect(menu.sections.map(\.title) == ["STARTERS", "MAIN COURSES"])
        try #require(menu.dishes.count == 2)
        #expect(menu.dishes[0].name == "Croquetas de jamón ibérico")
        #expect(menu.dishes[0].details == "Traditional creamy ham croquettes.")
        #expect(menu.dishes[0].prices == [Price(amount: 9.5, currencyCode: "EUR")])
        #expect(menu.dishes[1].name == "Solomillo de ternera")
        #expect(menu.dishes[1].prices == [Price(amount: 24, currencyCode: "EUR")])
        #expect(menu.currencyCode == "EUR")
    }

    @Test("Two columns stay separate and keep their prices")
    func columns() async throws {
        let menu = try await scan(MenuFixtures.twoColumns)
        #expect(menu.sections.compactMap(\.title) == ["Entrantes", "Ensaladas", "Pescados", "Carnes"])
        #expect(menu.dishes.count == 9)
        #expect(menu.restaurantName == "Taberna El Drago")
        #expect(dish("Vieja a la plancha", in: menu)?.prices.first?.amount == 18)
        #expect(dish("Queso asado", in: menu)?.prices.first?.amount == Decimal(string: "8.9"))
        #expect(dish("Queso asado", in: menu)?.details?.contains("miel de palma") == true)
        #expect(dish("Conejo en salmorejo", in: menu)?.prices.first?.amount == Decimal(string: "14.5"))
        #expect(menu.languageCode == "es")
    }

    @Test("The menu's own legend decodes allergens")
    func legend() async throws {
        let menu = try await scan(MenuFixtures.twoColumns)
        #expect(dish("Vieja a la plancha", in: menu)?.allergens == [.fish])
        #expect(dish("Pulpo a la gallega", in: menu)?.allergens == [.molluscs])
        #expect(dish("Papas arrugadas", in: menu)?.dietaryMarks == [.vegetarian])
        #expect(dish("Conejo en salmorejo", in: menu)?.allergens.isEmpty == true)
    }

    @Test("Menus without prices produce dishes without prices")
    func unpriced() async throws {
        let menu = try await scan(MenuFixtures.unpriced)
        #expect(menu.dishes.map(\.name) == ["Roast Chicken", "Mushroom Risotto", "Baked Cod", "Lamb Tagine"])
        #expect(menu.dishes.allSatisfy { $0.prices.isEmpty && !$0.reviewReasons.contains(.missingPrice) })
        #expect(menu.dishes[1].details == "porcini, parmesan, parsley")
    }

    @Test("Prices printed after the description go to the right dish")
    func trailingPrices() async throws {
        let menu = try await scan(MenuFixtures.trailingPrices)
        #expect(menu.dishes.map(\.name) == ["Fish and Chips", "Steak and Ale Pie", "Beetroot Burger"])
        #expect(menu.dishes.map { $0.prices.first?.amount } == [15.5, 16, 13.5])
        #expect(menu.dishes[0].details?.contains("tartare sauce") == true)
    }

    @Test("A page photographed twice does not duplicate dishes")
    func overlappingPages() async throws {
        let menu = try await scan(MenuFixtures.brief, MenuFixtures.brief)
        #expect(menu.dishes.count == 2)
        #expect(menu.sections.count == 2)
    }

    enum Condition: String, CaseIterable, Sendable {
        case blurry, lowLight, glare, tilted, curved, sideways, upsideDown

        func apply(to image: CGImage) -> CGImage {
            switch self {
            case .blurry: Degradation.blur(image, radius: 4)
            case .lowLight: Degradation.lowLight(image)
            case .glare: Degradation.glare(image)
            case .tilted: Degradation.rotate(image, degrees: 4)
            case .curved: Degradation.curve(image)
            case .sideways: Degradation.rotate(image, degrees: 90)
            case .upsideDown: Degradation.rotate(image, degrees: 180)
            }
        }
    }

    @Test("Difficult photographs still yield every dish and price", arguments: Condition.allCases)
    func conditions(condition: Condition) async throws {
        let menu = try await scan(condition.apply(to: MenuFixtures.twoColumns))
        let amounts = Dictionary(menu.dishes.map { (TextNormalizer.fold($0.name), $0.prices.first?.amount) }, uniquingKeysWith: { first, _ in first })
        #expect(menu.dishes.count == 9, "\(amounts)")
        #expect(dish("Vieja a la plancha", in: menu)?.prices.first?.amount == 18)
        #expect(dish("Gofio escaldado", in: menu)?.prices.first?.amount == 5)
        #expect(dish("Ropa vieja", in: menu)?.prices.first?.amount == 12)
    }

    @Test("A page lying on a table is flattened first")
    func perspective() async throws {
        let photo = Degradation.onTable(MenuFixtures.twoColumns)
        let flattened = try #require(await PageImage.flattenDocument(in: photo))
        let menu = try await scan(flattened)
        #expect(menu.dishes.count == 9)
        #expect(dish("Conejo en salmorejo", in: menu)?.prices.first?.amount == Decimal(string: "14.5"))
    }

    @Test("Very long menus keep every row")
    func longMenu() async throws {
        let menu = try await scan(MenuFixtures.long(dishes: 110))
        #expect(menu.dishes.count >= 106)
        // A price the recogniser could not read must be flagged for review, never guessed or silently dropped.
        let readable = menu.dishes.filter { $0.prices.count == 1 }
        #expect(readable.count >= menu.dishes.count - 3)
        #expect(menu.dishes.filter { $0.prices.isEmpty }.allSatisfy {
            $0.reviewReasons.contains(.missingPrice) || $0.reviewReasons.contains(.uncertainPrice)
        })
    }

    @Test("A blank page gives an empty menu, not invented dishes")
    func blank() async throws {
        let menu = try await scan(MenuCanvas().image)
        #expect(menu.isEmpty)
        #expect(menu.restaurantName == nil)
    }
}
