import Foundation
import Testing
@testable import MenuCore

@Suite("Dish identification")
struct IdentificationTests {
    let identifier = DishIdentifier()

    private func id(_ name: String, details: String? = nil, _ context: MenuContext = MenuContext()) -> String? {
        identifier.match(name: name, details: details, context: context)?.dish.id
    }

    @Test("The catalogue is complete and every photograph can be credited")
    func catalogue() {
        let dishes = DishCatalog.shared.dishes
        #expect(dishes.count >= 280)
        #expect(Set(dishes.map(\.id)).count == dishes.count)
        for dish in dishes {
            #expect(!dish.summary(in: "en").isEmpty && !dish.summary(in: "es").isEmpty, "\(dish.id)")
            #expect(!dish.ingredients(in: "en").isEmpty && !dish.ingredients(in: "es").isEmpty, "\(dish.id)")
            if let image = dish.image {
                #expect(image.url.scheme == "https" && ImageLicense.isReusable(image.license), "\(dish.id): \(image.license)")
                #expect(image.author?.isEmpty == false || !image.license.lowercased().hasPrefix("cc by"), "\(dish.id) needs an author")
            }
        }
    }

    @Test("Names in different spellings and languages find the same dish", arguments: [
        ("PULPO A LA GALLEGA", "pulpo-gallega"), ("Pulpo a feira", "pulpo-gallega"),
        ("Papas arrugadas con mojo rojo", "papas-arrugadas"), ("Croquetas de jamón ibérico", "croquetas-jamon"),
        ("Croquetas caseras de jamón", "croquetas-jamon"), ("Caesar salad", "caesar-salad"), ("Ensalada César con pollo", "caesar-salad"),
    ])
    func names(name: String, expected: String) {
        #expect(id(name) == expected)
    }

    @Test("A Spanish tortilla is an omelette, a Mexican tortilla is not")
    func tortilla() {
        #expect(id("Tortilla española") == "tortilla-espanola")
        #expect(id("Tortilla de patatas") == "tortilla-espanola")
        #expect(id("Tortillas de maíz") != "tortilla-espanola")
        #expect(id("Tortilla francesa") != "tortilla-espanola")
    }

    @Test("Ropa vieja follows the menu's cuisine, and stays undecided without evidence")
    func ropaVieja() throws {
        let canarian = MenuContext(languageCode: "es", cuisineWeights: ["canarian": 3])
        let cuban = MenuContext(languageCode: "es", cuisineWeights: ["cuban": 3])
        #expect(id("Ropa vieja", canarian) == "ropa-vieja-canaria")
        #expect(id("Ropa vieja", cuban) == "ropa-vieja-cubana")
        #expect(id("Ropa vieja", details: "Garbanzos, papas y pulpo") == "ropa-vieja-canaria")
        let undecided = try #require(identifier.match(name: "Ropa vieja"))
        #expect(undecided.isAmbiguous)
        #expect(undecided.quality == .related)
        #expect(undecided.score <= 0.6)
    }

    @Test("Regional evidence on the page sets the context")
    func context() {
        let menu = ParsedMenu(sections: [ParsedSection(title: "Entrantes", dishes: [
            ParsedDish(name: "Papas arrugadas con mojo"), ParsedDish(name: "Ropa vieja"), ParsedDish(name: "Gofio escaldado"),
        ])], footnotes: ["IGIC incluido"], languageCode: "es")
        let context = identifier.context(for: menu)
        #expect(context.dominantCuisine == "canarian")
        #expect(id("Ropa vieja", context) == "ropa-vieja-canaria")
    }

    @Test("The filling matters: other proteins never pass as the named dish")
    func conflicts() {
        #expect(id("Pizza carbonara") != "spaghetti-carbonara")
        #expect(identifier.match(name: "Croquetas de bacalao").map { $0.quality == .related && $0.score < 0.8 } ?? true)
        #expect(id("Paella de verduras") != "paella-marisco")
        #expect(id("Tarta de zanahoria") != "tarta-santiago")
    }

    @Test("Unknown or invented names are not forced into a match", arguments: [
        "Sueño de la abuela Pilar", "El Capricho", "Sorpresa del chef", "Nº 7", "",
    ])
    func unknown(name: String) {
        #expect(id(name) == nil)
    }

    @Test("Equivalent names share a cache key, different dishes do not")
    func cacheKeys() {
        func key(_ name: String) -> String { DishImageQuery(name: name, match: identifier.match(name: name)).cacheKey }
        #expect(key("CROQUETAS DE JAMÓN") == key("Croquetas de jamón"))
        #expect(key("Croquetas de jamón") != key("Croquetas de bacalao"))
    }
}
