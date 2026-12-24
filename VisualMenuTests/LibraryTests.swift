import CoreGraphics
import Foundation
import MenuCore
import SwiftData
import Testing
import UIKit
@testable import VisualMenu

/// Answers every request with an error, so no test ever touches the network.
struct OfflineClient: HTTPClient {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}

/// Refuses everything until the photo service has "recovered", then answers that it knows no such dish.
actor BusyServer: HTTPClient {
    private var refusals: Int
    init(refusals: Int) { self.refusals = refusals }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard refusals == 0 else { refusals -= 1; throw HTTPError.rateLimited(retryAfter: 60) }
        return (Data(#"{"results":[]}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!)
    }
}

/// No photo exists anywhere, and the illustration server answers with a small picture. Records what it was sent.
actor IllustrationServer: HTTPClient {
    private(set) var requests: [URLRequest] = []

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let isIllustration = request.url?.host() == "images.example"
        if isIllustration { requests.append(request) }
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 64, height: 48)) }
        let headers = ["Content-Type": isIllustration ? "image/png" : "application/json", "X-Image-Provider": "Test model"]
        return (isIllustration ? picture : Data(#"{"results":[]}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: headers)!)
    }
}

func menu(_ sections: [(String, [ParsedDish])], name: String? = "Casa Prueba") -> ParsedMenu {
    var parsed = ParsedMenu()
    parsed.restaurantName = name
    parsed.languageCode = "es"
    parsed.currencyCode = "EUR"
    parsed.sections = sections.map { ParsedSection(title: $0.0, dishes: $0.1) }
    return parsed
}

func dish(_ name: String, _ amount: Decimal? = nil, details: String? = nil) -> ParsedDish {
    ParsedDish(name: name, details: details, prices: amount.map { [Price(amount: $0, currencyCode: "EUR")] } ?? [])
}

@Suite("Library")
struct LibraryTests {
    let folder = URL.temporaryDirectory.appending(path: "LibraryTests-\(UUID().uuidString)")
    let container: ModelContainer
    let library: MenuLibrary

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        container = try Self.open(folder)
        library = MenuLibrary(context: container.mainContext, files: PageFiles(root: folder.appending(path: "Pages")))
    }

    static func open(_ folder: URL) throws -> ModelContainer {
        try ModelContainer(for: MenuRecord.self, DishRecord.self, CorrectionRecord.self, configurations: ModelConfiguration(url: folder.appending(path: "Library.store")))
    }

    func edit(_ dish: DishRecord, name: String? = nil, details: String? = nil, prices: [Price]? = nil, section: UUID? = nil) -> MenuLibrary.DishEdit {
        .init(name: name ?? dish.name, details: details ?? dish.details ?? "", prices: prices ?? dish.prices, sectionID: section ?? dish.sectionID)
    }

    let sample = menu([("Entrantes", [dish("Croquetas", 9.5, details: "De jamón"), dish("Gazpacho", 6.8)]), ("Postres", [dish("Flan", 4)])])

    @Test func `A saved menu reopens with everything in place`() throws {
        let id = try library.save(sample, pages: [], origin: .camera).menu.id
        // A second container reads what is on disk, as the next launch would.
        let context = ModelContext(try Self.open(folder))
        let saved = try #require(try context.fetch(FetchDescriptor<MenuRecord>()).first)
        #expect(saved.id == id)
        #expect(saved.displayTitle == "Casa Prueba")
        #expect(saved.sections.map(\.title) == ["Entrantes", "Postres"])
        #expect(saved.dishes(in: saved.sections[0]).map(\.name) == ["Croquetas", "Gazpacho"])
        #expect(saved.dishes(in: saved.sections[0])[0].prices.first?.amount == 9.5)
        #expect(saved.dishes(in: saved.sections[0])[0].details == "De jamón")
    }

    @Test func `Corrections stay when a page is read again`() throws {
        let record = try library.save(sample, pages: [], origin: .camera).menu
        let croquetas = try #require(record.dishes.first { $0.name == "Croquetas" })
        try library.edit(croquetas, edit(croquetas, name: "Croquetas de la abuela", prices: [Price(amount: 10, currencyCode: "EUR")], section: record.sections[1].id))
        try library.delete(try #require(record.dishes.first { $0.name == "Gazpacho" }))
        try library.update(record, with: sample, pages: [])
        #expect(Set(record.dishes.map(\.name)) == ["Croquetas de la abuela", "Flan"])
        let kept = try #require(record.dishes.first { $0.name.hasPrefix("Croquetas") })
        #expect(kept.prices.first?.amount == 10)
        #expect(kept.sectionID == record.sections[1].id)
    }

    @Test func `Scanning a menu again carries favourites over but takes the new prices`() throws {
        let first = try library.save(sample, pages: [], origin: .camera).menu
        let flan = try #require(first.dishes.first { $0.name == "Flan" })
        flan.isFavorite = true
        let newer = menu([("Entrantes", [dish("Croquetas", 11), dish("Gazpacho", 7)]), ("Postres", [dish("Flan", 5)])])
        let result = try library.save(newer, pages: [], origin: .camera)
        #expect(result.previous?.id == first.id)
        #expect(result.menu.seriesID == first.seriesID)
        let second = try #require(result.menu.dishes.first { $0.name == "Flan" })
        #expect(second.isFavorite)
        #expect(second.prices.first?.amount == 5)
        #expect(library.versions(of: result.menu).count == 2)
    }

    @Test func `A different menu is not mistaken for an earlier one`() throws {
        _ = try library.save(sample, pages: [], origin: .camera)
        let other = menu([("Mains", [dish("Ramen", 12), dish("Gyoza", 6), dish("Mochi", 4)])], name: "Other")
        #expect(try library.save(other, pages: [], origin: .camera).previous == nil)
    }

    @Test func `A corrected name is reused on other menus`() throws {
        let record = try library.save(menu([("", [dish("Cr0quetas"), dish("Sopa")])]), pages: [], origin: .camera).menu
        let wrong = try #require(record.dishes.first { $0.name == "Cr0quetas" })
        try library.edit(wrong, edit(wrong, name: "Croquetas"))
        let other = try library.save(menu([("", [dish("Cr0quetas"), dish("Paella"), dish("Fideuá"), dish("Flan")])], name: "Other"), pages: [], origin: .camera).menu
        #expect(other.dishes.contains { $0.name == "Croquetas" })
    }

    @Test func `Renaming a dish drops the old picture but keeps the person's own`() throws {
        let record = try library.save(sample, pages: [], origin: .camera).menu
        let flan = try #require(record.dishes.first { $0.name == "Flan" })
        flan.image = DishImage(source: .representative, provider: "Test", fileName: "a", subject: "Flan", confidence: 1)
        try library.edit(flan, edit(flan, name: "Tarta"))
        #expect(flan.image == nil)
        flan.image = DishImage(source: .personal, provider: "", fileName: "b", subject: "Tarta", confidence: 1)
        try library.edit(flan, edit(flan, name: "Tarta de queso"))
        #expect(flan.image != nil)
    }

    @Test func `Deleting removes scans from disk, and clearing removes everything`() throws {
        let record = try library.save(sample, pages: [], origin: .camera).menu
        let file = library.files.url(menu: record.id, page: 0)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: file)
        try library.delete(record)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try container.mainContext.fetchCount(FetchDescriptor<DishRecord>()) == 0)

        let another = try library.save(sample, pages: [], origin: .camera).menu
        let flan = try #require(another.dishes.first { $0.name == "Flan" })
        try library.edit(flan, edit(flan, name: "Pudin"))
        try library.deleteEverything()
        #expect(try container.mainContext.fetchCount(FetchDescriptor<MenuRecord>()) == 0)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<CorrectionRecord>()) == 0)
    }

    @Test(arguments: [("9,50", Decimal(string: "9.5")), ("9.50", Decimal(string: "9.5")), ("12", 12), ("", nil), ("abc", nil), ("1.2.3", nil), ("-4", nil), ("9,505", nil)] as [(String, Decimal?)])
    func `Typed prices are read the same in every region`(text: String, expected: Decimal?) {
        #expect(DishDraft.amount(from: text) == expected)
    }

    @Test func `Opening the editor and saving changes nothing`() throws {
        let record = try library.save(menu([("", [ParsedDish(name: "Vino", prices: [Price(amount: 3.5, currencyCode: "EUR", label: "copa"), Price(amount: 18, currencyCode: "EUR", label: "botella")])])]), pages: [], origin: .camera).menu
        let wine = try #require(record.dishes.first)
        let before = wine.prices
        try library.edit(wine, DishDraft(dish: wine, menu: record).edit)
        #expect(wine.prices == before)
    }
}

@Suite("Scanning and photos in the app")
struct ServiceTests {
    let services: AppServices
    let defaults: UserDefaults

    init() throws {
        let folder = URL.temporaryDirectory.appending(path: "ServiceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = try #require(UserDefaults(suiteName: "ServiceTests-\(UUID().uuidString)"))
        services = AppServices(container: try LibraryTests.open(folder), folder: folder, settings: AppSettings(defaults: defaults, isGenerationConfigured: true), client: OfflineClient())
    }

    @Test func `The sample menu is read completely`() async throws {
        let url = try #require(Bundle.main.url(forResource: "SampleMenu", withExtension: "jpg"))
        var pages: [RecognizedPage] = []
        for try await event in services.scanner.scan([.photo(try Data(contentsOf: url))]) {
            if case .read(let page, menu: _) = event { pages.append(page.recognized) }
        }
        let parsed = await services.scanner.structure(pages)
        #expect(parsed.restaurantName == "Casa Marisol")
        #expect(parsed.sections.compactMap(\.title) == ["Para empezar", "Platos principales", "Postres"])
        let prices = Dictionary(uniqueKeysWithValues: parsed.dishes.map { ($0.name, $0.prices.first?.amount) })
        #expect(prices.count == 11)
        #expect(prices["Croquetas de jamón ibérico"] == 9.5)
        #expect(prices["Solomillo de ternera"] == 24)
        #expect(prices["Capricho de Marisol"] == .some(nil))
    }

    @Test func `Without a connection a dish is offered for retry and never gets a wrong photo`() async throws {
        let record = try services.library.save(menu([("", [dish("Croquetas", 9), dish("Capricho del chef")])]), pages: [], origin: .camera).menu
        await services.photos.findRemaining(in: record)
        #expect(record.dishes.allSatisfy { $0.image == nil })
        let known = try #require(record.dishes.first { $0.name == "Croquetas" })
        #expect(services.photos.status[known.id] == .failed)
    }

    @Test func `Dishes are looked up again by themselves after the photo service was busy`() async throws {
        let folder = URL.temporaryDirectory.appending(path: "Busy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let services = AppServices(container: try LibraryTests.open(folder), folder: folder, settings: AppSettings(defaults: defaults, isGenerationConfigured: false), client: BusyServer(refusals: 1))
        let record = try services.library.save(menu([("", [dish("Capricho del chef")])]), pages: [], origin: .camera).menu
        await services.photos.findRemaining(in: record)
        #expect(services.photos.status[record.dishes[0].id] == .failed)
        await services.photos.findRemaining(in: record, retryingAfter: [.milliseconds(10)])
        #expect(services.photos.status[record.dishes[0].id] == .unavailable)
    }

    @Test func `AI images need both a server and permission`() throws {
        #expect(!services.settings.imagePolicy.allowsGeneration)
        services.settings.generationConsent = .granted
        #expect(services.settings.imagePolicy.allowsGeneration)
        #expect(AppSettings(defaults: defaults, isGenerationConfigured: true).generationConsent == .granted)
        #expect(!AppSettings(defaults: defaults, isGenerationConfigured: false).imagePolicy.allowsGeneration)
    }

    @Test func `An illustration is requested only after permission, sends menu facts only, and is labelled`() async throws {
        let server = IllustrationServer()
        let folder = URL.temporaryDirectory.appending(path: "Illustrations-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let services = AppServices(
            container: try LibraryTests.open(folder), folder: folder, settings: AppSettings(defaults: defaults, isGenerationConfigured: true),
            configuration: AppConfiguration(info: ["ImageAPIHost": "images.example"]), client: server
        )
        let record = try services.library.save(menu([("", [dish("Capricho de Marisol", 14, details: "Calabaza asada y requesón")])], name: "Casa Secreta"), pages: [], origin: .camera).menu
        let special = record.dishes[0]
        await services.photos.find(for: special)
        #expect(special.image == nil)
        #expect(await server.requests.isEmpty)

        services.settings.generationConsent = .granted
        services.photos.reconsiderMissing()
        #expect(services.photos.status[special.id] == nil)
        await services.photos.find(for: special)
        #expect(special.image?.source == .generated)
        #expect(special.image?.provider == "Test model")
        let requests = await server.requests
        #expect(requests.count == 1)
        let body = String(decoding: requests.first?.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("Calabaza"))
        #expect(!body.contains("Casa Secreta") && !body.contains("14"))
    }

    @Test func `The menu exports as a PDF`() async throws {
        let record = try services.library.save(menu([("Platos", (1...40).map { dish("Plato \($0)", 9) })]), pages: [], origin: .camera).menu
        let url = try await MenuPDF.write(record, photos: services.photos)
        let document = try #require(CGPDFDocument(url as CFURL))
        #expect(document.numberOfPages > 2)
    }

    @Test func `Every text exists in Spanish`() throws {
        let path = try #require(Bundle.main.path(forResource: "es", ofType: "lproj"))
        let spanish = try #require(Bundle(path: path))
        #expect(spanish.localizedString(forKey: "Scan Menu", value: nil, table: nil) == "Escanear carta")
        #expect(String(localized: "\(1) dishes", bundle: spanish, locale: Locale(identifier: "es")) == "1 plato")
        #expect(String(localized: "\(3) dishes", bundle: spanish, locale: Locale(identifier: "es")) == "3 platos")
    }
}
