import Foundation
import MenuCore
import Observation

/// Search, filters and order of one open menu.
@Observable
final class MenuBrowser {
    enum Order: Hashable, CaseIterable {
        case menu, priceUp, priceDown
    }

    var search = ""
    var order = Order.menu
    var showsFavoritesOnly = false
    /// Marks printed by the restaurant. Dishes must carry all of them.
    var marks: Set<DietaryMark> = []

    var isFiltering: Bool { showsFavoritesOnly || !marks.isEmpty }
    var isNarrowed: Bool { isFiltering || !search.trimmingCharacters(in: .whitespaces).isEmpty }

    struct Group: Identifiable {
        /// Section identifier, or a fixed one when the menu is sorted by price.
        var id: UUID
        var section: SectionInfo?
        var dishes: [DishRecord]
    }

    private static let sortedGroupID = UUID()

    func clear() {
        search = ""
        showsFavoritesOnly = false
        marks = []
    }

    func groups(of menu: MenuRecord) -> [Group] {
        let sections = menu.sections
        let positions = Dictionary(sections.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let dishes = menu.dishes.filter { !$0.isDeleted && matches($0) }
        switch order {
        case .menu:
            let bySection = Dictionary(grouping: dishes, by: \.sectionID)
            return sections.compactMap { section in
                guard let members = bySection[section.id], !members.isEmpty else { return nil }
                return Group(id: section.id, section: section, dishes: members.sorted { $0.order < $1.order })
            }
        case .priceUp, .priceDown:
            let priced = dishes.map { dish in (dish, dish.prices.map(\.amount).min(), positions[dish.sectionID] ?? 0) }
            let sorted = priced.sorted { lhs, rhs in
                switch (lhs.1, rhs.1) {
                case (let left?, let right?) where left != right: order == .priceUp ? left < right : left > right
                // Dishes without a price go last either way.
                case (_?, nil): true
                case (nil, _?): false
                default: (lhs.2, lhs.0.order) < (rhs.2, rhs.0.order)
                }
            }
            return sorted.isEmpty ? [] : [Group(id: Self.sortedGroupID, section: nil, dishes: sorted.map(\.0))]
        }
    }

    func matches(_ dish: DishRecord) -> Bool {
        if showsFavoritesOnly, !dish.isFavorite { return false }
        if !marks.isEmpty, !marks.isSubset(of: Self.expanded(dish.facts.dietaryMarks)) { return false }
        let wanted = TextNormalizer.tokens(search)
        guard !wanted.isEmpty else { return true }
        let text = TextNormalizer.fold([dish.name, dish.details, dish.translatedDetails].compactMap { $0 }.joined(separator: " "))
        return wanted.allSatisfy(text.contains)
    }

    /// Something marked vegan is also vegetarian; nothing else follows from a mark.
    private static func expanded(_ marks: [DietaryMark]) -> Set<DietaryMark> {
        marks.contains(.vegan) ? Set(marks).union([.vegetarian]) : Set(marks)
    }

    static func availableMarks(in menu: MenuRecord) -> [DietaryMark] {
        let used = menu.dishes.reduce(into: Set<DietaryMark>()) { $0.formUnion(expanded($1.facts.dietaryMarks)) }
        return DietaryMark.allCases.filter(used.contains)
    }
}
