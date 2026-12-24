import CoreGraphics
import Foundation
import NaturalLanguage

/// Turns positioned text into sections and dishes.
///
/// The parser only regroups what was read. Every name, description and price it returns is a
/// substring of the scanned text, which is what keeps it from inventing content.
public struct MenuParser: Sendable {
    public init() {}

    public func parse(_ pages: [RecognizedPage]) -> ParsedMenu {
        let allText = pages.flatMap(\.lines).map(\.text)
        let allowsBareInteger = Self.printsBareIntegers(pages)
        var context = Context(allowsBareInteger: allowsBareInteger)

        let pageRows = pages.map { page in
            LayoutAnalyzer.columns(in: page).map { column in
                Self.reunitingPrices(column.rows.map { Row($0, allowsBareInteger: allowsBareInteger) })
            }
        }
        let everyRow = pageRows.flatMap { $0 }.flatMap { $0 }
        guard !everyRow.isEmpty else { return ParsedMenu() }

        for text in allText { context.legend.merge(AnnotationParser.legend(in: text)) }
        // One stray match such as "a pescado" is not a legend.
        if context.legend.allergens.count + context.legend.diets.count < 2, !everyRow.contains(where: { $0.isNotice }) {
            context.legend = AnnotationLegend()
        }
        let shared = Self.profile(of: pageRows.flatMap { $0 })

        var menu = ParsedMenu()
        menu.languageCode = Self.dominantLanguage(of: allText)
        menu.dateText = Self.dateText(in: allText)

        var sections: [ParsedSection] = []
        for (pageIndex, columns) in pageRows.enumerated() {
            // A drinks list or a second document is often set differently, so each page is judged on its own
            // unless it holds too little text to tell.
            context.profile = columns.reduce(0) { $0 + $1.count } >= 8 ? Self.profile(of: columns) : shared
            for (columnIndex, rows) in columns.enumerated() {
                var rows = rows
                if pageIndex == 0, columnIndex == 0 || columns[0].count <= 2, menu.restaurantName == nil {
                    menu.restaurantName = Self.extractMasthead(from: &rows, isBanner: columnIndex == 0 && columns.count > 1 && rows.count <= 3, context: context)
                }
                let result = assemble(rows, context: context)
                menu.footnotes += result.notices
                for (offset, section) in result.sections.enumerated() {
                    let continuesPrevious = offset == 0 && section.title == nil && !sections.isEmpty
                    if continuesPrevious {
                        sections[sections.count - 1].dishes += section.dishes
                    } else {
                        sections.append(section)
                    }
                }
            }
        }
        menu.sections = Self.doubtingPrices(sections)
        return MenuFinisher.finish(menu, pageCount: pages.count)
    }

    /// Where many prices could not be read, the ones that could may be wrong too: a chalkboard's 130 was read as 30.
    private static func doubtingPrices(_ sections: [ParsedSection]) -> [ParsedSection] {
        let dishes = sections.flatMap(\.dishes)
        let unreadable = dishes.count { !$0.reviewReasons.isDisjoint(with: [.uncertainPrice, .missingPrice]) }
        guard unreadable >= 2, dishes.contains(where: { $0.reviewReasons.contains(.uncertainPrice) }), Double(unreadable) >= Double(dishes.count) * 0.3 else { return sections }
        var sections = sections
        for section in sections.indices {
            for dish in sections[section].dishes.indices where !sections[section].dishes[dish].prices.isEmpty {
                sections[section].dishes[dish].reviewReasons.insert(.uncertainPrice)
            }
        }
        return sections
    }

    // MARK: Rows

    struct Row: Sendable {
        var text: String
        var price: PriceParser.Result
        var codes: [String]
        var symbols: [DietaryMark]
        var height: CGFloat
        var rect: CGRect
        var region: PageRegion
        var confidence: Double
        var gapAbove: CGFloat = .infinity
        var isNotice: Bool
        var isUppercase: Bool
        var startsLowercase: Bool
        var words: [String]
        /// The row as printed, kept to see how it ended before cleaning.
        var raw: String

        /// Digits were visible where a price belongs, but they could not be read as one.
        var hasGarbledPrice = false
        var endsWithComma: Bool
        /// Printed with a list dash or bullet in front of a capitalised name.
        var hasBullet = false
        var introducesSizes: Bool

        init(_ row: LayoutRow, allowsBareInteger: Bool) {
            var texts: [String] = [], priceTexts: [String] = []
            introducesSizes = row.introducesSizes
            for segment in row.segments {
                if !texts.isEmpty, let price = PriceParser.priceBesideNoise(in: segment.text) {
                    priceTexts.append(price)
                // An unreadable price must not leak into the dish name.
                } else if row.segments.count > 1, !segment.text.contains(where: \.isLetter) || !texts.isEmpty, PriceParser.looksLikeGarbledPrice(segment.text),
                   AnnotationParser.extractCodes(from: segment.text).codes.isEmpty {
                    hasGarbledPrice = true
                } else if let readable = PriceParser.removingUnreadableTail(from: segment.text) {
                    hasGarbledPrice = true
                    texts.append(readable)
                } else if PriceParser.isPriceOnly(segment.text), !(texts.isEmpty && row.segments.count == 1 && Int(segment.text) == nil && segment.text.contains(where: \.isLetter)) {
                    priceTexts.append(segment.text)
                } else {
                    texts.append(segment.text)
                }
            }
            raw = (texts + priceTexts).joined(separator: " ")
            let extracted = AnnotationParser.extractCodes(from: texts.joined(separator: " "))
            // An isolated number in a price column is a price even when the menu prints no currency.
            let hasIsolatedPrice = !priceTexts.isEmpty
            var parsed = PriceParser.parse(([extracted.text] + priceTexts).joined(separator: " "), allowsBareInteger: hasIsolatedPrice || allowsBareInteger)
            let trailing = AnnotationParser.extractCodes(from: parsed.text)
            parsed.text = trailing.text
            if !row.priceLabels.isEmpty, parsed.prices.count == row.priceLabels.count {
                for (index, label) in row.priceLabels.enumerated() where label != nil { parsed.prices[index].label = label }
            }
            price = parsed
            text = parsed.text
            codes = extracted.codes + trailing.codes
            symbols = extracted.symbols + trailing.symbols
            height = row.typeSize
            rect = row.rect
            region = PageRegion(page: row.page, rect: row.region)
            let relevant = row.segments.filter { $0.text.count > 1 }
            confidence = (relevant.isEmpty ? row.segments : relevant).map(\.confidence).min() ?? 0
            isNotice = !parsed.hasPrice && Self.looksLikeNotice(raw)
            let letters = parsed.text.filter(\.isLetter)
            isUppercase = letters.count >= 3 && letters.allSatisfy(\.isUppercase)
            startsLowercase = parsed.text.first(where: \.isLetter)?.isLowercase ?? false
            words = TextNormalizer.tokens(parsed.text)
            endsWithComma = extracted.text.hasSuffix(",")
            hasBullet = !startsLowercase && raw.range(of: #"^\s*[-–—•·]+\s*\p{L}"#, options: .regularExpression) != nil
        }

        /// True when a price is printed on this row, even if it could not be read reliably.
        var hasPrice: Bool { price.hasPrice || hasGarbledPrice }
        /// "(vanilla)" on its own line always belongs to the name above it.
        var isParenthesis: Bool { text.hasPrefix("(") && !hasPrice }
        var hasLetters: Bool { text.contains(where: \.isLetter) }
        var endsWithConnective: Bool {
            guard let last = text.split(separator: " ").last?.lowercased() else { return false }
            return endsWithComma || text.count(where: { $0 == "(" }) > text.count(where: { $0 == ")" }) || raw.hasSuffix("-") || (MenuLexicon.connectives.contains(last) && !hasPrice)
        }

        private static func looksLikeNotice(_ text: String) -> Bool {
            let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            if folded.hasPrefix("*") { return true }
            if MenuLexicon.noticePatterns.contains(where: { folded.range(of: $0, options: .regularExpression) != nil }) { return true }
            let legend = AnnotationParser.legend(in: text)
            let count = legend.allergens.count + legend.diets.count
            if count >= 2 { return true }
            // "7. Milk" on its own line of a vertical legend.
            let tokens = TextNormalizer.tokens(text)
            guard count == 1, let code = tokens.first else { return false }
            let rest = tokens.dropFirst().joined(separator: " ")
            return Int(code) != nil && AnnotationParser.allergen(named: rest) != nil
                || code.count <= 3 && MenuLexicon.dietaryNames[rest] != nil
        }
    }

    /// Typographic habits of this particular menu.
    struct Profile: Sendable {
        var nameHeight: CGFloat = 0
        var bodyHeight: CGFloat = 0
        var medianHeight: CGFloat = 0
        var medianGap: CGFloat = 0
        var namesAreUppercase = false
        var pricedShare = 0.0
        /// Tallest type size used often enough to be dish names rather than headings.
        var recurringHeight: CGFloat = 0
        var pricesTrail = false
        var hasPrices: Bool { pricedShare > 0.12 }

        init() {}

        init(rows: [Row]) {
            func median(_ values: [CGFloat]) -> CGFloat {
                let sorted = values.filter(\.isFinite).sorted()
                return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
            }
            let text = rows.filter { $0.hasLetters && !$0.isNotice }
            let priced = text.filter(\.hasPrice), unpriced = text.filter { !$0.hasPrice }
            medianHeight = median(text.map(\.height))
            nameHeight = median(priced.map(\.height))
            let smallUnpriced = unpriced.filter { !MenuParser.isLexicalHeading($0) && (nameHeight == 0 || $0.height < nameHeight * 1.1) }
            // With only large unpriced text there are no descriptions, just headings.
            bodyHeight = median((smallUnpriced.isEmpty && nameHeight == 0 ? unpriced : smallUnpriced).map(\.height))
            medianGap = median(rows.map(\.gapAbove))
            namesAreUppercase = !priced.isEmpty && Double(priced.count(where: \.isUppercase)) / Double(priced.count) > 0.6
            let prices = rows.count(where: \.hasPrice)
            pricedShare = text.isEmpty ? 0 : Double(prices) / Double(text.count)

            let plain = text.filter { !MenuParser.isLexicalHeading($0) }.map(\.height).sorted(by: >)
            recurringHeight = plain.first { height in
                Double(plain.count { abs($0 - height) <= height * 0.1 }) >= max(3, Double(plain.count) * 0.2)
            } ?? 0
        }
    }

    struct Context: Sendable {
        var allowsBareInteger: Bool
        var legend = AnnotationLegend()
        var profile = Profile()
        var hasPrices: Bool { profile.hasPrices }
    }

    /// A price printed slightly above its dish becomes a row of its own. When the row before it is already
    /// priced and the dish below is not, it belongs to the dish below.
    private static func reunitingPrices(_ rows: [Row]) -> [Row] {
        var result: [Row] = []
        for row in rows {
            if let loose = result.last, loose.price.hasPrice, !loose.hasLetters, !loose.hasGarbledPrice,
               row.hasLetters, !row.hasPrice, !row.isParenthesis, !row.startsLowercase, !row.isNotice,
               result.count >= 2, result[result.count - 2].hasPrice || result[result.count - 2].isParenthesis,
               row.rect.minY - loose.rect.maxY < row.rect.height * 0.3,
               row.rect.midY - loose.rect.midY < loose.rect.midY - result[result.count - 2].rect.midY {
                var joined = row
                joined.price.prices = loose.price.prices
                joined.price.note = loose.price.note
                joined.price.isUncertain = loose.price.isUncertain
                joined.rect = row.rect.union(loose.rect)
                joined.region = row.region.union(loose.region)
                result[result.count - 1] = joined
            } else {
                result.append(row)
            }
        }
        return measureGaps(result)
    }

    private static func measureGaps(_ rows: [Row]) -> [Row] {
        var rows = rows
        for index in rows.indices.dropFirst() {
            rows[index].gapAbove = max(0, rows[index].rect.minY - rows[index - 1].rect.maxY)
        }
        return rows
    }

    /// Some menus print "Burger 12" with no currency. Require the pattern to repeat before trusting it.
    private static func printsBareIntegers(_ pages: [RecognizedPage]) -> Bool {
        var trailing = 0, isolated = 0, explicit = 0, total = 0
        for line in pages.flatMap(\.lines) {
            let text = line.text.trimmingCharacters(in: .whitespaces)
            guard text.count > 0 else { continue }
            total += 1
            if PriceParser.parse(text).hasPrice { explicit += 1; continue }
            guard PriceParser.parse(text, allowsBareInteger: true).hasPrice else { continue }
            if text.contains(where: \.isLetter) { trailing += 1 } else { isolated += 1 }
        }
        guard explicit * 2 < trailing + isolated else { return false }
        return trailing + isolated >= 3 && Double(trailing + isolated) / Double(max(total, 1)) > 0.18
    }

    // MARK: Headings

    static func headingStrength(_ row: Row, profile: Profile) -> Double {
        guard row.hasLetters, !row.words.isEmpty, row.words.count <= 7, !row.isNotice else { return 0 }
        let meaningful = row.words.filter { !MenuLexicon.headingFillers.contains($0) }
        let known = meaningful.count { MenuLexicon.sectionWords.contains($0) }
        let isLexical = !meaningful.isEmpty && known == meaningful.count
        let isSetMenu = MenuLexicon.setMenuPhrases.contains { TextNormalizer.fold(row.text).hasPrefix($0) }

        var strength = 0.0
        if isLexical || isSetMenu { strength += 0.7 } else if known > 0, meaningful.count <= 4 { strength += 0.25 }
        let usesRecurringNames = profile.pricesTrail || profile.pricedShare <= 0.12
        let reference = max(profile.nameHeight, profile.bodyHeight, profile.medianHeight * 0.8, usesRecurringNames ? profile.recurringHeight : 0)
        if reference > 0 {
            if row.height > reference * 1.45 { strength += 0.5 } else if row.height > reference * 1.18 { strength += 0.3 } else if row.height < reference * 0.82 { strength -= 0.25 }
        }
        if row.isUppercase, !profile.namesAreUppercase { strength += 0.3 }
        if row.gapAbove > max(profile.medianGap * 2, row.height * 0.8) { strength += 0.12 }
        // Handwriting is often read without its capitals, so a known heading keeps its weight.
        if row.startsLowercase, !(isLexical && row.height >= reference * 0.9) { strength -= 0.5 }
        if row.text.contains(","), !isLexical { strength -= 0.4 }
        if row.text.hasSuffix(".") { strength -= 0.3 }
        if row.endsWithConnective { strength -= 0.5 }
        if row.words.count > 4, !isLexical { strength -= 0.25 }
        return strength
    }

    /// The restaurant's name usually sits above the first heading in the largest type.
    /// - Parameter isBanner: The rows span several columns, so they introduce the page instead of listing dishes.
    private static func extractMasthead(from rows: inout [Row], isBanner: Bool, context: Context) -> String? {
        let profile = context.profile
        let firstContent = rows.firstIndex { $0.hasPrice || headingStrength($0, profile: profile) >= 0.6 && !isGenericTitle($0.text) && isLexicalHeading($0) } ?? (isBanner ? rows.count : context.hasPrices ? 0 : min(1, rows.count))
        guard firstContent > 0 else { return nil }
        let masthead = rows[..<firstContent]
        // With prices around, a trailing-price menu may start with a dish name right after the masthead.
        guard let tallest = masthead.filter({ $0.hasLetters && !$0.isNotice && !isGenericTitle($0.text) && $0.words.count <= 7 }).max(by: { $0.height < $1.height }),
              tallest.height > profile.medianHeight * 1.3,
              let tallestIndex = masthead.firstIndex(where: { $0.region == tallest.region })
        else {
            rows.removeAll { row in masthead.contains { $0.region == row.region } && isGenericTitle(row.text) }
            return nil
        }
        // Drop the masthead and small taglines next to it, but keep anything that could be a dish.
        var end = tallestIndex + 1
        while end < firstContent, !context.hasPrices || rows[end].height < profile.medianHeight * 0.95 || isGenericTitle(rows[end].text), rows[end].gapAbove < tallest.height, context.hasPrices {
            end += 1
        }
        let name = PriceParser.clean(tallest.text)
        rows.removeSubrange(..<end)
        return name.isEmpty ? nil : name
    }

    static func isLexicalHeading(_ row: Row) -> Bool {
        let meaningful = row.words.filter { !MenuLexicon.headingFillers.contains($0) }
        return !meaningful.isEmpty && meaningful.allSatisfy(MenuLexicon.sectionWords.contains)
    }

    private static func isGenericTitle(_ text: String) -> Bool {
        MenuLexicon.genericTitles.contains(TextNormalizer.fold(text))
    }

    // MARK: Assembly

    private struct Block {
        var heading: Row?
        var rows: [Row] = []
    }

    private func assemble(_ rows: [Row], context: Context) -> (sections: [ParsedSection], notices: [String]) {
        var notices: [String] = []
        var blocks: [Block] = [Block()]
        let isBulleted = rows.count(where: \.hasBullet) >= 3
        for (index, row) in rows.enumerated() {
            if row.introducesSizes, row.hasLetters, !row.hasPrice {
                // "Natural cocoa base   S  M  L" under a title describes the table, it is not a dish.
                if blocks[blocks.count - 1].heading == nil || !blocks[blocks.count - 1].rows.isEmpty {
                    blocks.append(Block(heading: row))
                } else {
                    notices.append(row.raw)
                }
                continue
            }
            if isBulleted, !row.hasBullet, !row.hasPrice, !row.isNotice, row.hasLetters, index + 1 < rows.count, rows[index + 1].hasBullet,
               index == 0 || rows[index - 1].hasPrice {
                blocks.append(Block(heading: row))
                continue
            }
            if row.isNotice {
                notices.append(row.raw)
                continue
            }
            if !row.hasLetters, !row.hasPrice { continue }
            if isHeading(row, at: index, in: rows, context: context) {
                // Two headings in a row: the first one is a parent title such as "FOOD".
                if let last = blocks.last, last.rows.isEmpty, let parent = last.heading {
                    if Self.isLexicalHeading(parent), !Self.isLexicalHeading(row), !parent.hasPrice {
                        // "Mains" followed by "Fish and Chips": the second line is the first dish.
                        blocks[blocks.count - 1].rows.append(row)
                    } else {
                        blocks[blocks.count - 1].heading = row
                    }
                } else {
                    blocks.append(Block(heading: row))
                }
            } else {
                blocks[blocks.count - 1].rows.append(row)
            }
        }

        let pricesTrail = context.profile.pricesTrail
        let sections = blocks.compactMap { block -> ParsedSection? in
            let dishes: [ParsedDish] = if !context.hasPrices {
                assembleUnpriced(block.rows, context: context)
            } else if pricesTrail {
                assembleTrailing(block.rows, context: context)
            } else {
                assembleLeading(block.rows, context: context)
            }
            guard !dishes.isEmpty else {
                if let heading = block.heading, block.rows.isEmpty { notices.append(heading.raw) }
                return nil
            }
            return ParsedSection(title: block.heading.map { PriceParser.clean($0.text) }, note: block.heading.flatMap(Self.note), dishes: dishes)
        }
        return (sections, notices)
    }

    private func isHeading(_ row: Row, at index: Int, in rows: [Row], context: Context) -> Bool {
        var strength = Self.headingStrength(row, profile: context.profile)
        let following = rows[(index + 1)...].prefix(3)
        if row.hasPrice {
            // "MENÚ DEL DÍA 15€" followed by its courses is a heading with a price attached.
            let coursesFollow = following.count >= 2 && following.prefix(2).allSatisfy { !$0.hasPrice && !$0.isNotice }
            return strength >= 0.95 && coursesFollow && Self.isLexicalHeading(row)
        }
        // Where prices sit beside names, larger unpriced text right above a priced dish is a heading.
        if context.hasPrices, !context.profile.pricesTrail, let next = following.first, next.hasPrice, next.hasLetters,
           row.height > context.profile.nameHeight * 1.12, !row.startsLowercase, !row.endsWithConnective { strength += 0.3 }
        guard strength >= 0.6 else { return false }
        guard let next = following.first else { return Self.isLexicalHeading(row) }
        // A price directly below a non-lexical line means the line is a dish name.
        if !next.hasLetters, next.hasPrice { return false }
        if !Self.isLexicalHeading(row), context.hasPrices, !following.contains(where: \.hasPrice) { return false }
        return true
    }

    private static func note(from heading: Row) -> String? {
        guard heading.hasPrice else { return nil }
        let raw = heading.raw as NSString
        let range = raw.range(of: heading.text)
        guard range.location != NSNotFound else { return heading.raw }
        let note = PriceParser.clean(raw.replacingCharacters(in: range, with: " "))
        return note.isEmpty ? nil : note
    }

    private static func splitAtLexicalHeadings(_ rows: [Row]) -> [[Row]] {
        var blocks: [[Row]] = [[]]
        for row in rows where !row.isNotice {
            if !row.hasPrice, isLexicalHeading(row) { blocks.append([]) } else { blocks[blocks.count - 1].append(row) }
        }
        return blocks
    }

    /// Decides whether this menu prints the price after the description instead of next to the name.
    private static func profile(of columns: [[Row]]) -> Profile {
        var profile = Profile(rows: columns.flatMap { $0 })
        profile.pricesTrail = profile.hasPrices && pricesTrailDescriptions(columns.flatMap(splitAtLexicalHeadings))
        return profile
    }

    private static func pricesTrailDescriptions(_ blocks: [[Row]]) -> Bool {
        // When the price comes last, every dish has at least one line without a price above it.
        let lines = blocks.joined().filter(\.hasLetters)
        guard lines.count(where: { !$0.hasPrice }) >= lines.count(where: \.hasPrice) else { return false }

        var leading = 0, trailing = 0
        for rows in blocks where rows.count >= 2 {
            guard let first = rows.first, let last = rows.last else { continue }
            if first.hasPrice, first.hasLetters { leading += 2 }
            if !last.hasPrice { leading += 1 }
            if !first.hasPrice, !first.endsWithConnective { trailing += 2 }
            if last.hasPrice { trailing += 1 }
            // A lone price below text is the clearest sign of all.
            trailing += rows.count { !$0.hasLetters && $0.hasPrice }
        }
        return trailing > leading
    }

    private func assembleLeading(_ rows: [Row], context: Context) -> [ParsedDish] {
        var drafts: [Draft] = []
        var prefix: Row?
        for (index, row) in rows.enumerated() {
            if row.hasPrice, row.hasLetters {
                var draft = Draft(row)
                if let start = prefix { draft.prepend(start) }
                prefix = nil
                drafts.append(draft)
            } else if row.hasPrice {
                if let last = drafts.indices.last { drafts[last].add(prices: row) }
            } else if let last = drafts.indices.last, drafts[last].expectsMoreName, !row.hasBullet {
                drafts[last].extendName(with: row)
            } else if row.isParenthesis, let last = drafts.indices.last {
                drafts[last].addDetails(row)
            } else if row.hasBullet {
                drafts.append(Draft(row))
            } else {
                let next = index + 1 < rows.count ? rows[index + 1] : nil
                if row.endsWithConnective, let next, next.hasPrice, resemblesName(row, context: context) || drafts.isEmpty {
                    prefix = row
                } else if resemblesName(row, context: context) || drafts.isEmpty {
                    drafts.append(Draft(row))
                } else {
                    drafts[drafts.count - 1].addDetails(row)
                }
            }
        }
        return drafts.compactMap { $0.build(context: context) }
    }

    private func assembleTrailing(_ rows: [Row], context: Context) -> [ParsedDish] {
        var drafts: [Draft] = []
        var isOpen = false
        for row in rows {
            if row.isParenthesis, let last = drafts.indices.last {
                drafts[last].addDetails(row)
                continue
            }
            if row.hasBullet { isOpen = false }
            if !isOpen, !row.hasPrice, !row.hasBullet, let last = drafts.indices.last, drafts[last].expectsMoreName {
                drafts[last].extendName(with: row)
                continue
            }
            guard isOpen, let last = drafts.indices.last else {
                if row.hasLetters {
                    drafts.append(Draft(row))
                    isOpen = !row.hasPrice
                } else if let last = drafts.indices.last {
                    drafts[last].add(prices: row)
                }
                continue
            }
            if drafts[last].expectsMoreName {
                drafts[last].extendName(with: row)
            } else if row.hasLetters {
                drafts[last].addDetails(row)
            }
            if row.hasPrice {
                drafts[last].add(prices: row)
                isOpen = false
            }
        }
        return drafts.compactMap { $0.build(context: context) }
    }

    private func assembleUnpriced(_ rows: [Row], context: Context) -> [ParsedDish] {
        var drafts: [Draft] = []
        for row in rows {
            guard let last = drafts.indices.last else {
                drafts.append(Draft(row))
                continue
            }
            if drafts[last].expectsMoreName {
                drafts[last].extendName(with: row)
            } else if readsLikeDetails(row, after: drafts[last]) {
                drafts[last].addDetails(row)
            } else {
                drafts.append(Draft(row))
            }
        }
        return drafts.compactMap { $0.build(context: context) }
    }

    /// An unpriced row that is set like the dish names rather than like the descriptions.
    private func resemblesName(_ row: Row, context: Context) -> Bool {
        let profile = context.profile
        guard !row.startsLowercase, !row.text.hasSuffix("."), row.words.count <= 9 else { return false }
        if profile.namesAreUppercase { return row.isUppercase }
        guard profile.nameHeight > 0, profile.bodyHeight > 0, profile.nameHeight > profile.bodyHeight * 1.12 else { return false }
        return abs(row.height - profile.nameHeight) < abs(row.height - profile.bodyHeight) && !row.text.contains(",")
    }

    private func readsLikeDetails(_ row: Row, after draft: Draft) -> Bool {
        if row.startsLowercase || row.text.hasPrefix("(") { return true }
        if draft.isUppercase, !row.isUppercase { return true }
        if row.isUppercase, !draft.isUppercase { return false }
        if row.height < draft.height * 0.86 { return true }
        if row.height > draft.height * 1.16 { return false }
        if row.text.hasSuffix(".") && row.words.count > 3 { return true }
        return row.words.count > 9 || row.text.count(where: { $0 == "," }) >= 2 && row.words.count > 5
    }

    // MARK: Utilities

    static func dominantLanguage(of texts: [String]) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageHints = [.spanish: 0.3, .english: 0.3, .french: 0.1, .italian: 0.1, .german: 0.08, .portuguese: 0.07, .catalan: 0.05]
        recognizer.processString(texts.joined(separator: "\n"))
        return recognizer.dominantLanguage?.rawValue
    }

    private static func dateText(in texts: [String]) -> String? {
        let patterns = [
            #"\b\d{1,2}\s+(?:de\s+)?(?:enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|octubre|noviembre|diciembre|january|february|march|april|may|june|july|august|september|october|november|december)(?:\s+(?:de\s+)?\d{4})?\b"#,
            #"\b\d{1,2}/\d{1,2}/\d{2,4}\b"#,
            #"\b(?:primavera|verano|oto[ñn]o|invierno|spring|summer|autumn|fall|winter)\s+20\d{2}\b"#,
        ]
        for text in texts {
            for pattern in patterns {
                if let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) { return String(text[range]) }
            }
        }
        return nil
    }
}

extension MenuParser {
    /// A dish under construction.
    struct Draft {
        private var nameParts: [String]
        private var details: [String] = []
        private var prices: [Price]
        private var priceNote: String?
        private var codes: [String]
        private var symbols: [DietaryMark]
        private var region: PageRegion
        private var confidence: Double
        private var isPriceUncertain: Bool
        private(set) var expectsMoreName: Bool
        let height: CGFloat
        let isUppercase: Bool

        init(_ row: Row) {
            nameParts = [row.text + (row.endsWithComma ? "," : "")]
            prices = row.price.prices
            priceNote = row.price.note
            codes = row.codes
            symbols = row.symbols
            region = row.region
            confidence = row.confidence
            isPriceUncertain = row.price.isUncertain || row.hasGarbledPrice
            expectsMoreName = row.endsWithConnective || row.hasPrice && MenuLexicon.connectives.contains(row.words.last ?? "") && row.words.count > 1
            height = row.height
            isUppercase = row.isUppercase
            if let trailing = row.price.trailingText { details.append(trailing) }
        }

        mutating func prepend(_ row: Row) {
            nameParts.insert(row.text, at: 0)
            absorb(row)
        }

        mutating func extendName(with row: Row) {
            nameParts.append(row.text + (row.endsWithComma ? "," : ""))
            expectsMoreName = row.endsWithConnective
            absorb(row)
        }

        mutating func addDetails(_ row: Row) {
            guard !row.text.isEmpty else { return }
            if let last = details.last, last.hasSuffix("-"), row.startsLowercase {
                details[details.count - 1] = String(last.dropLast()) + row.text
            } else {
                let isWrapped = row.isParenthesis && row.text.hasSuffix(")") && row.text.count(where: { $0 == "(" }) == 1
                details.append((isWrapped ? String(row.text.dropFirst().dropLast()) : row.text) + (row.endsWithComma ? "," : ""))
            }
            if let trailing = row.price.trailingText { details.append(trailing) }
            absorb(row)
        }

        mutating func add(prices row: Row) {
            prices += row.price.prices
            priceNote = priceNote ?? row.price.note
            isPriceUncertain = isPriceUncertain || row.price.isUncertain
            region = region.union(row.region)
        }

        private mutating func absorb(_ row: Row) {
            codes += row.codes
            symbols += row.symbols
            region = region.union(row.region)
            confidence = min(confidence, row.confidence)
        }

        func build(context: Context) -> ParsedDish? {
            var name = PriceParser.clean(nameParts.joined(separator: " "))
            guard name.count(where: \.isLetter) >= 2 else { return nil }
            var description = details
            if let (short, rest) = Self.splitInlineDetails(name) {
                name = short
                description.insert(rest, at: 0)
            }
            let meaning = AnnotationParser.interpret(codes, legend: context.legend)
            var reasons: Set<ReviewReason> = []
            if confidence < 0.4 { reasons.insert(.lowTextConfidence) }
            if isPriceUncertain { reasons.insert(.uncertainPrice) }
            if context.profile.pricedShare > 0.35, prices.isEmpty, priceNote == nil { reasons.insert(.missingPrice) }
            return ParsedDish(
                name: name,
                details: description.isEmpty ? nil : description.joined(separator: " "),
                prices: prices,
                priceNote: priceNote,
                dietaryMarks: Array(Set(symbols + meaning.diets)).sorted { $0.rawValue < $1.rawValue },
                allergens: meaning.allergens,
                unexplainedCodes: meaning.unexplained,
                confidence: confidence,
                reviewReasons: reasons,
                region: region
            )
        }

        /// Splits "Burrata: tomate, pesto y rúcula" and similar one-line layouts.
        static func splitInlineDetails(_ name: String) -> (String, String)? {
            for separator in [" – ", " — ", " - ", " | ", ": "] {
                guard let range = name.range(of: separator) else { continue }
                let head = String(name[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let tail = String(name[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if head.count(where: \.isLetter) >= 3, tail.split(separator: " ").count >= 2 { return (head, tail) }
            }
            // The closing bracket is easily lost in recognition.
            if let open = name.firstIndex(of: "("), name.hasSuffix(")") || !name[open...].contains(")") {
                let head = String(name[..<open]).trimmingCharacters(in: .whitespaces)
                let inside = String(name[name.index(after: open)...]).replacing(")", with: "")
                if head.count >= 3, inside.split(separator: " ").count >= 3 { return (head, inside) }
            }
            let pieces = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pieces.count == 2, name.count(where: { $0 == "," }) >= 2, name.split(separator: " ").count > 6, pieces[0].split(separator: " ").count <= 5, pieces[0].count >= 3 {
                return (pieces[0], pieces[1])
            }
            return nil
        }
    }
}
