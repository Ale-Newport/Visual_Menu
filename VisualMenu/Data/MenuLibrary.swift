import Foundation
import MenuCore
import SwiftData

/// Every change to saved menus goes through here.
final class MenuLibrary {
    let context: ModelContext
    let files: PageFiles
    private let identifier = DishIdentifier()

    init(context: ModelContext, files: PageFiles) {
        self.context = context
        self.files = files
    }

    // MARK: Saving scans

    struct SaveResult {
        var menu: MenuRecord
        /// The earlier scan this one was recognised as.
        var previous: MenuRecord?
    }

    /// Saves a new scan. When it is a menu scanned before, favourites, corrections and photos carry over.
    func save(_ parsed: ParsedMenu, pages: [RecognizedPage], origin: MenuOrigin, sourceURL: URL? = nil) throws -> SaveResult {
        let previous = try previousScan(of: parsed)
        let menu = MenuRecord(origin: origin, sourceURL: sourceURL)
        context.insert(menu)
        menu.pages = pages
        if let previous {
            menu.seriesID = previous.seriesID
            menu.customTitle = previous.customTitle
            menu.restaurantName = previous.restaurantName
        }
        apply(parsed, to: menu, carryingOverFrom: previous?.dishes ?? [])
        try context.save()
        return SaveResult(menu: menu, previous: previous)
    }

    /// Replaces a menu's structure after its pages changed, keeping everything edited by hand.
    func update(_ menu: MenuRecord, with parsed: ParsedMenu, pages: [RecognizedPage]) throws {
        menu.pages = pages
        apply(parsed, to: menu, carryingOverFrom: [])
        try context.save()
    }

    private func apply(_ parsed: ParsedMenu, to menu: MenuRecord, carryingOverFrom earlier: [DishRecord]) {
        menu.restaurantName = parsed.restaurantName ?? menu.restaurantName
        menu.restaurantNameIsConfirmed = parsed.restaurantNameIsConfirmed
        menu.languageCode = parsed.languageCode
        menu.currencyCode = parsed.currencyCode ?? menu.currencyCode
        menu.dateText = parsed.dateText
        menu.footnotes = parsed.footnotes
        menu.cuisineWeights = identifier.context(for: parsed).cuisineWeights

        let corrections = Dictionary((try? context.fetch(FetchDescriptor<CorrectionRecord>()))?.map { ($0.recognizedKey, $0.correctedName) } ?? [], uniquingKeysWith: { first, _ in first })
        var existing = menu.dishes
        var earlier = earlier
        let oldSections = menu.sections
        var sections: [SectionInfo] = []

        for section in parsed.sections {
            // Reusing the identifier keeps the reading position and hand-made moves intact.
            let known = oldSections.first { $0.title.map(TextNormalizer.fold) == section.title.map(TextNormalizer.fold) && !sections.map(\.id).contains($0.id) }
            let info = SectionInfo(id: known?.id ?? section.id, title: section.title, note: section.note)
            sections.append(info)
            var order = 0
            for dish in section.dishes where !menu.removedKeys.contains(TextNormalizer.fold(dish.name)) {
                if let index = Self.bestMatch(for: dish.name, in: existing) {
                    let record = existing.remove(at: index)
                    record.refresh(with: dish, sectionID: info.id, order: order)
                } else {
                    let record = DishRecord(dish, sectionID: info.id, order: order)
                    context.insert(record)
                    record.menu = menu
                    if let index = Self.bestMatch(for: dish.name, in: earlier) {
                        record.carryOver(from: earlier.remove(at: index))
                    } else if let corrected = corrections[TextNormalizer.fold(dish.name)] {
                        record.name = corrected
                    }
                }
                order += 1
            }
        }
        // Dishes no longer on any page go away, unless somebody wrote or changed them.
        for leftover in existing {
            if leftover.isEdited {
                if !sections.contains(where: { $0.id == leftover.sectionID }) {
                    sections.append(oldSections.first { $0.id == leftover.sectionID } ?? SectionInfo(id: leftover.sectionID, title: nil))
                }
            } else {
                context.delete(leftover)
            }
        }
        menu.sections = sections
    }

    private static func bestMatch(for name: String, in records: [DishRecord]) -> Int? {
        let key = TextNormalizer.fold(name)
        if let exact = records.firstIndex(where: { TextNormalizer.fold($0.recognizedName) == key || TextNormalizer.fold($0.name) == key }) { return exact }
        let scored = records.indices.map { ($0, TextNormalizer.similarity(TextNormalizer.fold(records[$0].recognizedName), key)) }
        return scored.filter { $0.1 >= 0.88 }.max { $0.1 < $1.1 }?.0
    }

    /// Finds the latest saved menu that shares most of its dishes with a new scan.
    func previousScan(of parsed: ParsedMenu) throws -> MenuRecord? {
        let names = Set(parsed.dishes.map { TextNormalizer.fold($0.name) })
        guard names.count >= 3 else { return nil }
        let menus = try context.fetch(FetchDescriptor<MenuRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        return menus.first { menu in
            if let new = parsed.restaurantName.map(TextNormalizer.fold), let old = menu.restaurantName.map(TextNormalizer.fold), TextNormalizer.similarity(new, old) < 0.6 { return false }
            let known = Set(menu.dishes.map { TextNormalizer.fold($0.recognizedName) })
            guard !known.isEmpty else { return false }
            return Double(names.intersection(known).count) / Double(min(names.count, known.count)) >= 0.65
        }
    }

    func versions(of menu: MenuRecord) -> [MenuRecord] {
        let series = menu.seriesID
        return (try? context.fetch(FetchDescriptor<MenuRecord>(predicate: #Predicate { $0.seriesID == series }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
    }

    // MARK: Corrections

    struct DishEdit: Equatable {
        var name: String
        var details: String
        var prices: [Price]
        var sectionID: UUID
    }

    func edit(_ dish: DishRecord, _ edit: DishEdit) throws {
        let name = edit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != dish.name {
            dish.name = name
            // What the dish is may have changed with its name.
            if dish.image?.source != .personal { dish.image = nil }
            dish.explanations = [:]
            try remember(correction: name, for: dish.recognizedName)
        }
        let details = edit.details.trimmingCharacters(in: .whitespacesAndNewlines)
        if details != dish.details ?? "" {
            dish.details = details.isEmpty ? nil : details
            dish.translatedDetails = nil
        }
        dish.prices = edit.prices
        if !edit.prices.isEmpty { dish.priceNote = nil }
        if edit.sectionID != dish.sectionID {
            dish.sectionID = edit.sectionID
            dish.order = (dish.menu?.dishes.filter { $0.sectionID == edit.sectionID }.map(\.order).max() ?? -1) + 1
        }
        dish.isEdited = true
        dish.facts.reviewReasons = []
        try context.save()
    }

    func confirm(_ dish: DishRecord) throws {
        dish.facts.reviewReasons = []
        try context.save()
    }

    private func remember(correction: String, for recognizedName: String) throws {
        let key = TextNormalizer.fold(recognizedName)
        guard !key.isEmpty else { return }
        if let known = try context.fetch(FetchDescriptor<CorrectionRecord>(predicate: #Predicate { $0.recognizedKey == key })).first {
            known.correctedName = correction
            known.updatedAt = .now
        } else {
            context.insert(CorrectionRecord(recognizedKey: key, correctedName: correction))
        }
    }

    func addDish(to menu: MenuRecord, _ edit: DishEdit) throws -> DishRecord {
        let order = (menu.dishes.filter { $0.sectionID == edit.sectionID }.map(\.order).max() ?? -1) + 1
        let record = DishRecord(ParsedDish(name: edit.name.trimmingCharacters(in: .whitespacesAndNewlines), details: edit.details.isEmpty ? nil : edit.details, prices: edit.prices), sectionID: edit.sectionID, order: order)
        record.isEdited = true
        context.insert(record)
        record.menu = menu
        if menu.sections.isEmpty { menu.sections = [SectionInfo(id: edit.sectionID, title: nil)] }
        try context.save()
        return record
    }

    func addSection(named title: String, to menu: MenuRecord) throws -> SectionInfo {
        let section = SectionInfo(id: UUID(), title: title.trimmingCharacters(in: .whitespacesAndNewlines))
        menu.sections.append(section)
        try context.save()
        return section
    }

    func renameSection(_ id: UUID, to title: String, in menu: MenuRecord) throws {
        guard let index = menu.sections.firstIndex(where: { $0.id == id }) else { return }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        menu.sections[index].title = title.isEmpty ? nil : title
        try context.save()
    }

    func delete(_ dish: DishRecord) throws {
        dish.menu?.removedKeys.append(TextNormalizer.fold(dish.recognizedName))
        context.delete(dish)
        try context.save()
    }

    func rename(_ menu: MenuRecord, to title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for version in versions(of: menu) { version.customTitle = title.isEmpty ? nil : title }
        try context.save()
    }

    // MARK: Deleting

    func delete(_ menu: MenuRecord) throws {
        files.deleteAll(menu: menu.id)
        context.delete(menu)
        try context.save()
    }

    func deleteEverything() throws {
        for menu in try context.fetch(FetchDescriptor<MenuRecord>()) { context.delete(menu) }
        for correction in try context.fetch(FetchDescriptor<CorrectionRecord>()) { context.delete(correction) }
        files.deleteEverything()
        try context.save()
    }
}

private extension DishRecord {
    /// Takes a fresh reading of the same dish without touching corrections.
    func refresh(with dish: ParsedDish, sectionID: UUID, order: Int) {
        let region = dish.region
        if isEdited {
            facts.region = region
            return
        }
        self.sectionID = sectionID
        self.order = order
        if recognizedName != dish.name, name == recognizedName { name = dish.name }
        recognizedName = dish.name
        details = dish.details
        priceNote = dish.priceNote
        prices = dish.prices
        facts = Facts(dish)
    }

    /// Prices are never carried over: the new scan is the truth about what things cost today.
    func carryOver(from old: DishRecord) {
        if old.name != old.recognizedName { name = old.name }
        favoritedAt = old.favoritedAt
        image = old.image
        explanations = old.explanations
        if details == old.details {
            translatedDetails = old.translatedDetails
            translationLanguage = old.translationLanguage
        }
    }
}
