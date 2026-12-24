import CoreGraphics
import Foundation
import Testing
@testable import MenuCore

/// A menu with known contents in one language, drawn and then read with the real recogniser.
struct ForeignMenu: Sendable, CustomTestStringConvertible {
    struct Item: Sendable { var name: String, price: String, amount: Decimal, details: String? = nil }

    var language: String
    var font = "Georgia"
    var sections: [(title: String, items: [Item])]
    var testDescription: String { "\(language), \(font)" }

    var image: CGImage {
        let canvas = MenuCanvas()
        var y: CGFloat = 200
        for (title, items) in sections {
            canvas.text(title, x: 140, y: y, size: 62, font: font)
            y += 100
            for item in items {
                canvas.item(item.name, item.price, left: 140, right: 1360, y: y, size: 44, font: font)
                if let details = item.details { canvas.text(details, x: 140, y: y + 52, size: 33, font: font, gray: 0.3) }
                y += 125
            }
            y += 60
        }
        return canvas.image
    }

    static let printed: [ForeignMenu] = [
        ForeignMenu(language: "fr", sections: [
            ("Entrées", [Item(name: "Soupe à l'oignon", price: "9,50 €", amount: 9.5, details: "gratinée au comté"), Item(name: "Œufs mayonnaise", price: "7,00 €", amount: 7)]),
            ("Plats", [Item(name: "Bœuf bourguignon", price: "19,00 €", amount: 19, details: "carottes, lardons et champignons"), Item(name: "Moules marinières", price: "16,50 €", amount: 16.5)]),
            ("Desserts", [Item(name: "Crème brûlée", price: "8,00 €", amount: 8)]),
        ]),
        ForeignMenu(language: "it", sections: [
            ("Antipasti", [Item(name: "Vitello tonnato", price: "€ 12,00", amount: 12, details: "salsa tonnata e capperi"), Item(name: "Burrata pugliese", price: "€ 11,00", amount: 11)]),
            ("Primi piatti", [Item(name: "Spaghetti alle vongole", price: "€ 15,00", amount: 15), Item(name: "Tagliatelle al ragù", price: "€ 13,50", amount: 13.5)]),
            ("Dolci", [Item(name: "Tiramisù della casa", price: "€ 6,00", amount: 6)]),
        ]),
        ForeignMenu(language: "de", sections: [
            ("Vorspeisen", [Item(name: "Kartoffelsuppe", price: "6,90 €", amount: 6.9, details: "mit Würstchen und Majoran")]),
            ("Hauptgerichte", [Item(name: "Wiener Schnitzel", price: "21,90 €", amount: 21.9, details: "mit Kartoffelsalat und Preiselbeeren"), Item(name: "Käsespätzle", price: "13,50 €", amount: 13.5, details: "mit Röstzwiebeln")]),
            ("Nachspeisen", [Item(name: "Apfelstrudel", price: "7,20 €", amount: 7.2)]),
        ]),
        ForeignMenu(language: "pt", sections: [
            ("Entradas", [Item(name: "Caldo verde", price: "4,50 €", amount: 4.5, details: "com chouriço e broa")]),
            ("Peixes", [Item(name: "Bacalhau à Brás", price: "14,00 €", amount: 14, details: "batata palha, ovo e azeitonas"), Item(name: "Polvo à lagareiro", price: "18,50 €", amount: 18.5)]),
            ("Sobremesas", [Item(name: "Pastel de nata", price: "2,20 €", amount: 2.2)]),
        ]),
        ForeignMenu(language: "ja", font: "HiraginoSans-W4", sections: [
            ("麺類", [Item(name: "醤油ラーメン", price: "¥900", amount: 900), Item(name: "天ぷらうどん", price: "¥1,100", amount: 1100)]),
            ("ご飯もの", [Item(name: "親子丼", price: "¥850", amount: 850), Item(name: "カレーライス", price: "¥800", amount: 800)]),
        ]),
    ]

    /// Fonts drawn by hand. They are tidier than real handwriting, so this is a lower bar than a chalkboard.
    static let handDrawn: [ForeignMenu] = ["BradleyHandITCTT-Bold", "Noteworthy-Light", "Chalkduster"].map { font in
        ForeignMenu(language: "es", font: font, sections: [
            ("Primeros", [Item(name: "Lentejas estofadas", price: "8,50 €", amount: 8.5), Item(name: "Ensalada mixta", price: "7,00 €", amount: 7)]),
            ("Segundos", [Item(name: "Pollo al ajillo", price: "11,00 €", amount: 11), Item(name: "Merluza a la plancha", price: "13,50 €", amount: 13.5)]),
        ])
    }
}

@Suite("Menus around the world")
struct WorldMenuTests {
    @Test("Names, prices, details and sections survive in other languages", arguments: ForeignMenu.printed + ForeignMenu.handDrawn)
    func languages(menu expected: ForeignMenu) async throws {
        let page = try await VisionTextRecognizer().recognize(expected.image, pageIndex: 0).page
        let menu = MenuParser().parse([page])
        #expect(menu.languageCode == expected.language)
        #expect(menu.sections.count == expected.sections.count, "\(menu.sections.map(\.title))")
        let items = expected.sections.flatMap(\.items)
        try #require(menu.dishes.count == items.count, "\(menu.dishes.map(\.name))")
        for (dish, item) in zip(menu.dishes, items) {
            #expect(TextNormalizer.similarity(TextNormalizer.fold(dish.name), TextNormalizer.fold(item.name)) > 0.85, "\(dish.name) for \(item.name)")
            #expect(dish.prices.first?.amount == item.amount, "\(dish.name)")
            #expect((dish.details == nil) == (item.details == nil), "\(dish.name): \(dish.details ?? "nothing")")
        }
    }

    @Test("Ornaments read as another script do not become dishes, but a bilingual menu keeps both")
    func ornaments() {
        func page(_ texts: [String]) -> RecognizedPage {
            RecognizedPage(index: 0, lines: texts.enumerated().map { TextLine(text: $1, rect: CGRect(x: 0.1, y: 0.05 + Double($0) * 0.06, width: 0.5, height: 0.03)) }, aspectRatio: 0.7)
        }
        let dishes = ["Croquetas 9,00 €", "Gazpacho 6,00 €", "Paella 18,00 €", "Lubina 21,00 €", "Entrecot 24,00 €", "Tortilla 8,00 €", "Pulpo 17,00 €", "Flan 5,00 €", "Helado 4,00 €"]
        #expect(MenuParser().parse([page(dishes + ["芥林 米"])]).dishes.count == 9)
        let bilingual = MenuParser().parse([page(dishes.prefix(5) + ["牛肉面 12,00 €", "炒饭 10,00 €", "春卷 5,00 €", "饺子 8,00 €", "酸辣汤 6,00 €"])])
        #expect(bilingual.dishes.count == 10)
    }

    // MARK: Real photographs

    /// Recognition results recorded from photographs on Wikimedia Commons, so layout is tested on real pages.
    private func recorded(_ name: String) throws -> ParsedMenu {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        return MenuParser().parse([try JSONDecoder().decode(RecognizedPage.self, from: Data(contentsOf: url))])
    }

    @Test("A coffee-shop board with a price per size")
    func sizeTable() throws {
        let menu = try recorded("size-table")
        #expect(menu.restaurantName == "CACAO CON CACAO")
        let drinks = menu.dishes.filter { !$0.prices.isEmpty }
        #expect(drinks.count == 15)
        let first = try #require(drinks.first)
        #expect(first.name == "CRIOLLO (CACAO NATURAL)")
        #expect(first.prices.map(\.amount) == [55, 60, 70, 79])
        // The "M" was not legible in the photograph, so that price stays unlabelled.
        #expect(first.prices.map(\.label) == ["P", "CH", nil, "G"])
        #expect(drinks.dropFirst().prefix(7).allSatisfy { $0.prices.map(\.amount) == [66, 76, 81] })
        #expect(drinks.last?.prices.map(\.label).suffix(2) == ["M", "G"])
    }

    @Test("A handwritten chalkboard keeps unreadable prices for the person to check")
    func chalkboard() throws {
        let menu = try recorded("chalkboard")
        #expect(menu.dishes.count == 4)
        #expect(menu.dishes[1].prices.map(\.amount) == [72])
        // The board says 130 and was read as 30, so even the readable prices must be offered for checking.
        #expect(menu.dishes.prefix(2).allSatisfy { $0.reviewReasons.contains(.uncertainPrice) })
        #expect(menu.dishes.suffix(2).allSatisfy { $0.prices.isEmpty && !$0.reviewReasons.isEmpty })
    }

    @Test("Prices in old francs")
    func francs() throws {
        let menu = try recorded("francs")
        #expect(menu.dishes.map { $0.prices.first?.amount } == [5, 5, 5, 5, 5, 5, 5, 5, nil, 10, 10])
        #expect(menu.dishes.first?.prices.first?.symbol == "fr.")
        #expect(menu.dishes[8].reviewReasons.contains(.missingPrice))
    }
}
