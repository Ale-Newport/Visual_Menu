import Foundation

/// Reads the schema.org data many restaurant sites publish next to their menu.
///
/// This is information the restaurant itself states, so names are confirmed and photos belong to the dish they sit on.
public enum StructuredMenu {
    public static func parse(html: String, pageURL: URL? = nil) -> ParsedMenu? {
        let blocks = html.matches(of: /<script[^>]*type\s*=\s*["']?application\/ld\+json["']?[^>]*>(.*?)<\/script>/.ignoresCase().dotMatchesNewlines()).map { String($0.1) }
        return parse(jsonBlocks: blocks, pageURL: pageURL)
    }

    public static func parse(jsonBlocks: [String], pageURL: URL? = nil) -> ParsedMenu? {
        let roots = jsonBlocks.compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) }
        guard !roots.isEmpty else { return nil }
        var reader = Reader(pageURL: pageURL)
        for root in roots { reader.index(root) }
        for root in roots { reader.walk(root, section: nil) }
        var menu = ParsedMenu(restaurantName: reader.restaurantName, restaurantNameIsConfirmed: reader.restaurantName != nil, sections: reader.sections.filter { !$0.dishes.isEmpty }, languageCode: reader.language)
        guard !menu.isEmpty else { return nil }
        menu = MenuFinisher.finish(menu)
        return menu
    }

    private struct Reader {
        let pageURL: URL?
        var restaurantName: String?
        var language: String?
        var sections: [ParsedSection] = []
        private var nodes: [String: [String: Any]] = [:]
        private var visited = Set<String>()
        private var depth = 0

        init(pageURL: URL?) { self.pageURL = pageURL }

        /// Collects nodes with an `@id` so references between blocks can be followed.
        mutating func index(_ value: Any) {
            if let list = value as? [Any] { list.forEach { index($0) } }
            guard let object = value as? [String: Any] else { return }
            if let id = object["@id"] as? String, object.count > nodes[id]?.count ?? 1 { nodes[id] = object }
            object.values.forEach { index($0) }
        }

        mutating func walk(_ value: Any, section: Int?) {
            guard depth < 24 else { return }
            depth += 1
            defer { depth -= 1 }
            if let list = value as? [Any] { return list.forEach { walk($0, section: section) } }
            guard var object = value as? [String: Any] else { return }
            if let id = object["@id"] as? String {
                if object.count == 1 { object = nodes[id] ?? object }
                // The same node is often listed under the restaurant and again on its own.
                guard visited.insert(id).inserted else { return }
            }
            let types = Self.strings(object["@type"]).map { $0.lowercased().split(separator: "/").last.map(String.init) ?? "" }

            if !Set(types).isDisjoint(with: ["restaurant", "foodestablishment", "cafeorcoffeeshop", "barorpub", "bakery", "fastfoodrestaurant", "localbusiness", "icecreamshop", "brewery", "winery"]) {
                restaurantName = restaurantName ?? Self.text(object["name"])
            }
            if types.contains("menuitem") {
                if let dish = dish(from: object) {
                    let target = section ?? untitledSection()
                    sections[target].dishes.append(dish)
                }
                if let addOns = object["menuAddOn"] { walk(addOns, section: section) }
                return
            }
            var section = section
            if types.contains("menusection") {
                sections.append(ParsedSection(title: Self.text(object["name"]), note: Self.text(object["description"])))
                section = sections.count - 1
            } else if types.contains("menu") {
                language = language ?? Self.strings(object["inLanguage"]).first.map { String($0.prefix(2)).lowercased() }
            }
            for key in ["@graph", "mainEntity", "hasMenu", "menu", "hasMenuItem", "hasMenuSection", "itemListElement", "item", "hasOfferCatalog"] {
                if let child = object[key], !(child is String) { walk(child, section: section) }
            }
        }

        private mutating func untitledSection() -> Int {
            if let index = sections.firstIndex(where: { $0.title == nil }) { return index }
            sections.append(ParsedSection(title: nil))
            return sections.count - 1
        }

        private func dish(from object: [String: Any]) -> ParsedDish? {
            guard let name = Self.text(object["name"]), name.count <= 160 else { return nil }
            var dish = ParsedDish(name: name, details: Self.text(object["description"]).flatMap { TextNormalizer.fold($0) == TextNormalizer.fold(name) ? nil : $0 })
            for offer in Self.objects(object["offers"]) {
                let specification = Self.objects(offer["priceSpecification"]).first
                guard let amount = Self.amount(offer["price"] ?? specification?["price"]) else { continue }
                let currency = (offer["priceCurrency"] ?? specification?["priceCurrency"]) as? String
                dish.prices.append(Price(amount: amount, currencyCode: currency.flatMap { $0.count == 3 ? $0.uppercased() : nil }, label: Self.text(offer["name"])))
            }
            for diet in Self.strings(object["suitableForDiet"]) {
                let mark: DietaryMark? = switch diet.split(separator: "/").last.map({ $0.lowercased() }) {
                case "vegandiet": .vegan
                case "vegetariandiet": .vegetarian
                case "glutenfreediet": .glutenFree
                case "halaldiet": .halal
                case "kosherdiet": .kosher
                default: nil
                }
                if let mark, !dish.dietaryMarks.contains(mark) { dish.dietaryMarks.append(mark) }
            }
            dish.restaurantImageURL = Self.image(object["image"]).flatMap { URL(string: $0, relativeTo: pageURL)?.absoluteURL }.flatMap { $0.scheme == "https" ? $0 : nil }
            return dish
        }

        // MARK: Lenient JSON-LD access

        private static func objects(_ value: Any?) -> [[String: Any]] {
            if let object = value as? [String: Any] { return [object] }
            return (value as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
        }

        private static func strings(_ value: Any?) -> [String] {
            if let text = value as? String { return [text] }
            return (value as? [Any])?.compactMap { $0 as? String } ?? []
        }

        private static func image(_ value: Any?) -> String? {
            if let text = value as? String { return text }
            if let list = value as? [Any] { return list.lazy.compactMap { image($0) }.first }
            let object = value as? [String: Any]
            return (object?["url"] ?? object?["contentUrl"]) as? String
        }

        private static func text(_ value: Any?) -> String? {
            let raw = value as? String ?? (value as? [String: Any])?["@value"] as? String ?? strings(value).first
            guard let raw else { return nil }
            let plain = raw.replacing(/<[^>]+>/, with: " ").replacing("&amp;", with: "&").replacing("&#39;", with: "'").replacing("&quot;", with: "\"").replacing("&nbsp;", with: " ")
            let trimmed = plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return trimmed.isEmpty ? nil : trimmed
        }

        private static func amount(_ value: Any?) -> Decimal? {
            let amount: Decimal?
            if let number = value as? NSNumber { amount = Decimal(string: number.stringValue, locale: Locale(identifier: "en_US_POSIX")) }
            else if let text = value as? String { amount = PriceParser.parse(text, allowsBareInteger: true).prices.first?.amount }
            else { amount = nil }
            // Zero is what site builders write when nobody filled the price in.
            return amount.flatMap { $0 > 0 ? $0 : nil }
        }
    }
}
