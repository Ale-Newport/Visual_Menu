import CoreGraphics
import Foundation
import Testing
@testable import MenuCore

@Suite("Imports and structured data")
struct ImportTests {
    private static let html = """
    <html><head><script type="application/ld+json">
    {"@context":"https://schema.org","@graph":[
      {"@type":"Restaurant","@id":"#r","name":"Casa Marisol","hasMenu":{"@id":"#m"}},
      {"@type":"Menu","@id":"#m","inLanguage":"es-ES","hasMenuSection":[
        {"@type":"MenuSection","name":"Entrantes","hasMenuItem":[
          {"@type":"MenuItem","name":"Croquetas de jam\\u00f3n","description":"<b>Cremosas</b> &amp; caseras","image":"/fotos/croquetas.jpg","offers":{"@type":"Offer","price":"9.50","priceCurrency":"EUR"}},
          {"@type":"MenuItem","name":"Gazpacho","suitableForDiet":["https://schema.org/VeganDiet"],"image":"http://inseguro.example/g.jpg","offers":[{"price":0,"priceCurrency":"EUR"}]}]},
        {"@type":["MenuSection"],"name":"Vac\\u00eda","hasMenuItem":[]}]}]}
    </script></head><body></body></html>
    """

    @Test("Restaurant data gives confirmed names, exact prices and the restaurant's own photos")
    func structured() throws {
        let menu = try #require(StructuredMenu.parse(html: Self.html, pageURL: URL(string: "https://casamarisol.example/carta")))
        #expect(menu.restaurantName == "Casa Marisol" && menu.restaurantNameIsConfirmed)
        #expect(menu.languageCode == "es")
        #expect(menu.sections.map(\.title) == ["Entrantes"])
        let croquetas = menu.dishes[0], gazpacho = menu.dishes[1]
        #expect(croquetas.name == "Croquetas de jamón" && croquetas.details == "Cremosas & caseras")
        #expect(croquetas.prices == [Price(amount: Decimal(string: "9.5")!, currencyCode: "EUR")])
        #expect(croquetas.restaurantImageURL?.absoluteString == "https://casamarisol.example/fotos/croquetas.jpg")
        #expect(gazpacho.dietaryMarks == [.vegan])
        #expect(gazpacho.prices.isEmpty, "a zero from a site builder is not a price")
        #expect(gazpacho.restaurantImageURL == nil, "insecure addresses are not loaded")
    }

    @Test("Pages without usable data give nothing", arguments: ["", "<html></html>", #"<script type="application/ld+json">{oops</script>"#, #"<script type="application/ld+json">{"@type":"Restaurant","name":"X"}</script>"#])
    func noStructure(html: String) {
        #expect(StructuredMenu.parse(html: html) == nil)
    }

    @Test("Links are normalised, and anything that is not a web address is refused")
    func links() {
        #expect(MenuLink.url(from: " casamarisol.es/carta ")?.absoluteString == "https://casamarisol.es/carta")
        #expect(MenuLink.url(from: "http://casamarisol.es")?.absoluteString == "https://casamarisol.es")
        for text in ["", "WIFI:S:Bar;T:WPA;P:1234;;", "mailto:a@b.es", "javascript:alert(1)", "file:///etc/passwd", "hola que tal", "https://user:pw@casa.es", "localhost"] {
            #expect(MenuLink.url(from: text) == nil, "\(text)")
        }
    }

    private func pdf(_ images: [CGImage]) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
        for image in images {
            context.beginPDFPage(nil)
            context.draw(image, in: CGRect(x: 0, y: 0, width: 595, height: 833))
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    @Test("A PDF menu is read page by page with progress")
    func pdfScan() async throws {
        let pages = try PDFPages(data: pdf([MenuFixtures.brief, MenuFixtures.trailingPrices]))
        #expect(pages.count == 2)
        var prepared = 0, counts: [Int] = [], last: ParsedMenu?
        for try await event in MenuScanner().scan((0..<pages.count).map { .pdf(pages, index: $0) }) {
            switch event {
            case .prepared: prepared += 1
            case .read(let page, let menu): counts.append(menu.dishes.count); last = menu; #expect(page.recognized.index == counts.count - 1)
            case .unreadable: Issue.record("page could not be opened")
            }
        }
        #expect(prepared == 2)
        #expect(counts == [2, 5], "\(last?.dishes.map(\.name) ?? [])")
        #expect(last?.dishes.first?.name == "Croquetas de jamón ibérico")
        #expect(last?.dishes.last?.region?.page == 1)
    }

    @Test("Files that are not menus fail clearly")
    func unsupported() async throws {
        #expect(throws: ImportError.unsupportedFile) { try PDFPages(data: Data("not a pdf".utf8)) }
        var unreadable = 0
        for try await event in MenuScanner().scan([.photo(Data("nope".utf8)), .page(PageImage.jpegData(from: MenuFixtures.brief)!)]) {
            if case .unreadable = event { unreadable += 1 }
            if case .read(_, let menu) = event { #expect(menu.dishes.count == 2, "one bad page must not lose the others") }
        }
        #expect(unreadable == 1)
    }

    private actor SlowRecognizer: TextRecognizing {
        private(set) var started = 0
        func recognize(_ image: CGImage, pageIndex: Int) async throws -> (page: RecognizedPage, image: CGImage) {
            started += 1
            try await Task.sleep(for: .milliseconds(150))
            return (RecognizedPage(index: pageIndex, lines: [], aspectRatio: 1), image)
        }
    }

    @Test("Leaving the scan stops the remaining pages")
    func cancellation() async throws {
        let recognizer = SlowRecognizer()
        let data = PageImage.jpegData(from: MenuFixtures.brief)!
        let task = Task {
            for try await _ in MenuScanner(recognizer: recognizer).scan(Array(repeating: .page(data), count: 8)) {}
        }
        try await Task.sleep(for: .milliseconds(250))
        task.cancel()
        _ = await task.result
        try await Task.sleep(for: .milliseconds(250))
        #expect(await recognizer.started < 5)
    }
}

@Suite("Explanations")
struct ExplanationTests {
    private func explain(_ name: String, _ details: String? = nil, in language: String = "en") -> DishExplanation? {
        DishExplainer.explanation(name: name, details: details, match: DishIdentifier().match(name: name, details: details), language: language)
    }

    @Test("House creations get no explanation instead of an invented one", arguments: ["Capricho de Marisol", "El Especial del Chef", "La Rubia", "Momentos 2026"])
    func houseCreations(name: String) {
        #expect(explain(name) == nil)
    }

    @Test("Unknown dishes are explained by the words that are printed, and nothing else")
    func glossary() throws {
        let fish = try #require(explain("Lomo de corvina con pisto"))
        #expect(fish.origin == .glossary)
        #expect(fish.text.contains("Corvina: meagre, a firm white sea fish"))
        #expect(!fish.text.lowercased().contains("beef"))
        #expect(fish.typicalIngredients.isEmpty)
        let rice = try #require(explain("Arroz meloso de carabineros", "Con alioli"))
        #expect(rice.text.split(separator: "\n").count == 3)
        #expect(rice.text.contains("prawns") && rice.text.contains("garlic mayonnaise"))
        #expect(try #require(explain("Tagliatelle ai funghi porcini")).text.contains("Porcini: "))
    }

    @Test("Readers are not told what they already know")
    func ownLanguage() {
        let glossary = Glossary.shared
        #expect(glossary.entries(in: "Pollo con patatas", details: nil, language: "es").isEmpty)
        #expect(glossary.entries(in: "Pollo con patatas", details: nil, language: "en").map(\.meaning) == ["chicken", "potatoes"])
        #expect(glossary.entries(in: "Bogavante", details: nil, language: "es").isEmpty)
    }

    @Test("The glossary has one meaning per word")
    func glossaryIsConsistent() {
        #expect(Glossary.shared.count > 300)
        #expect(Glossary.shared.duplicates.isEmpty, "\(Glossary.shared.duplicates)")
    }

    @Test("Catalogue dishes are explained offline in both languages")
    func catalogue() throws {
        let spanish = try #require(explain("Pulpo a la gallega", in: "es"))
        let english = try #require(explain("Pulpo a la gallega"))
        #expect(spanish.text != english.text)
        #expect(english.typicalIngredients.contains { $0.contains("octopus") })
        guard case .catalog = spanish.origin else { Issue.record("expected the catalogue"); return }
    }
}

@Suite("Food check")
struct FoodCheckTests {
    // Labels Vision gave to real photographs.
    @Test("Raw nature and drawings are refused", arguments: [
        ["food": 0.84, "seafood": 0.84, "rocks": 0.6], ["underwater": 0.75, "coral_reef": 0.51, "seafood": 0.4, "food": 0.4], ["animal": 0.41, "plant": 0.53], ["illustrations": 0.5], ["seashell": 0.21], [:],
    ] as [[String: Double]])
    func refused(labels: [String: Double]) {
        #expect(VisionFoodVerifier.verdict(labels: labels) != .food)
    }

    @Test("Served dishes are accepted", arguments: [["tableware": 0.93, "food": 0.34], ["food": 0.95, "tableware": 0.2], ["cookware": 0.64, "food": 0.16], ["food": 0.95, "rocks": 0.1]] as [[String: Double]])
    func accepted(labels: [String: Double]) {
        #expect(VisionFoodVerifier.verdict(labels: labels) == .food)
    }
}
