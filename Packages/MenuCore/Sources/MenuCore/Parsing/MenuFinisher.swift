import Foundation

/// Whole-menu clean-up: shared currency, repeated sections and duplicated dishes.
public enum MenuFinisher {
    public static func finish(_ menu: ParsedMenu, pageCount: Int = 1) -> ParsedMenu {
        var menu = menu
        menu.sections = mergeRepeatedSections(menu.sections)
        menu.sections = removeDuplicates(menu.sections)
        menu.sections.removeAll(where: \.dishes.isEmpty)
        applySharedCurrency(to: &menu)
        var seen = Set<String>()
        menu.footnotes = menu.footnotes.filter { seen.insert(TextNormalizer.fold($0)).inserted }
        return menu
    }

    /// "Mains" continued on the next page should not become a second "Mains".
    private static func mergeRepeatedSections(_ sections: [ParsedSection]) -> [ParsedSection] {
        var result: [ParsedSection] = []
        for section in sections {
            if let title = section.title, let index = result.firstIndex(where: { $0.title.map(TextNormalizer.fold) == TextNormalizer.fold(title) }) {
                result[index].dishes += section.dishes
                result[index].note = result[index].note ?? section.note
            } else {
                result.append(section)
            }
        }
        return result
    }

    /// Merges the same dish photographed twice and flags near matches instead of guessing.
    static func removeDuplicates(_ sections: [ParsedSection]) -> [ParsedSection] {
        var result = sections
        var kept: [(section: Int, index: Int, key: String)] = []
        for sectionIndex in sections.indices {
            var survivors: [ParsedDish] = []
            for dish in sections[sectionIndex].dishes {
                let key = TextNormalizer.fold(dish.name)
                var isMerged = false
                var candidate = dish
                for entry in kept {
                    let existing = entry.section == sectionIndex ? survivors[entry.index] : result[entry.section].dishes[entry.index]
                    let samePrice = existing.prices.map(\.amount) == dish.prices.map(\.amount)
                    let similarity = TextNormalizer.similarity(entry.key, key)
                    let isOtherPage = existing.region?.page != dish.region?.page
                    let isSame = similarity == 1 && (samePrice || existing.prices.isEmpty || dish.prices.isEmpty)
                        || similarity >= 0.9 && samePrice && isOtherPage && !dish.prices.isEmpty && key.count > 8
                    if isSame {
                        let merged = merge(existing, dish)
                        if entry.section == sectionIndex { survivors[entry.index] = merged } else { result[entry.section].dishes[entry.index] = merged }
                        isMerged = true
                        break
                    }
                    if similarity >= 0.9, samePrice, !dish.prices.isEmpty, key.count > 8 { candidate.reviewReasons.insert(.possibleDuplicate) }
                }
                if !isMerged {
                    kept.append((sectionIndex, survivors.count, key))
                    survivors.append(candidate)
                }
            }
            result[sectionIndex].dishes = survivors
        }
        return result
    }

    private static func merge(_ first: ParsedDish, _ second: ParsedDish) -> ParsedDish {
        var (best, other) = second.confidence > first.confidence ? (second, first) : (first, second)
        best.id = first.id
        if (best.details ?? "").count < (other.details ?? "").count { best.details = other.details }
        if best.prices.isEmpty { best.prices = other.prices }
        best.priceNote = best.priceNote ?? other.priceNote
        best.dietaryMarks = Array(Set(best.dietaryMarks + other.dietaryMarks)).sorted { $0.rawValue < $1.rawValue }
        other.allergens.forEach { if !best.allergens.contains($0) { best.allergens.append($0) } }
        best.reviewReasons.formIntersection(other.reviewReasons)
        return best
    }

    /// Amounts without a symbol take the currency printed elsewhere on the same menu.
    private static func applySharedCurrency(to menu: inout ParsedMenu) {
        let prices = menu.dishes.flatMap(\.prices)
        var counts: [Price.CurrencyKey: Int] = [:]
        for price in prices { if let key = price.currencyKey { counts[key, default: 0] += 1 } }
        var dominant = counts.max { $0.value < $1.value }?.key
        if dominant == nil {
            let notes = menu.footnotes.joined(separator: " ").lowercased()
            if notes.contains("euro") || notes.contains("€") { dominant = .code("EUR") }
            else if notes.contains("£") || notes.contains("pounds") { dominant = .code("GBP") }
        }
        guard let dominant else { return }
        if case .code(let code) = dominant { menu.currencyCode = code }
        for section in menu.sections.indices {
            for dish in menu.sections[section].dishes.indices {
                for index in menu.sections[section].dishes[dish].prices.indices where menu.sections[section].dishes[dish].prices[index].currencyKey == nil {
                    switch dominant {
                    case .code(let code): menu.sections[section].dishes[dish].prices[index].currencyCode = code
                    case .symbol(let symbol): menu.sections[section].dishes[dish].prices[index].symbol = symbol
                    }
                }
            }
        }
    }
}

extension Price {
    enum CurrencyKey: Hashable { case code(String), symbol(String) }
    var currencyKey: CurrencyKey? {
        if let currencyCode { return .code(currencyCode) }
        if let symbol { return .symbol(symbol) }
        return nil
    }
}
