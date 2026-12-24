import Foundation

/// Finds prices inside a line of menu text without inventing or altering amounts.
public enum PriceParser {
    public struct Result: Equatable, Sendable {
        /// The line without its prices and dot leaders.
        public var text: String
        /// Text that followed the last price, such as "(min. 2 people)".
        public var trailingText: String?
        public var prices: [Price]
        public var note: String?
        /// True when characters had to be interpreted, for example "9,5O".
        public var isUncertain: Bool

        public var hasPrice: Bool { !prices.isEmpty || note != nil }
    }

    private static let number = #"(?:\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?|\d{1,4}(?:\s?[.,]\s?\d{1,2})?)"#
    private static let symbolsBefore = #"(?:US\$|MX\$|R\$|A\$|C\$|S/\.?|CHF|EUR|USD|GBP|Fr\.|€|\$|£|¥|₩|₹|₺|฿|₫)"#
    private static let symbolsAfter = #"(?:€|£|\$|¥|₩|₹|₺|฿|₫|EUROS?|EUR|USD|GBP|CHF|SEK|NOK|DKK|PLN|frs?\.?|kr\.?|zł|lei|Kč|Ft|円|元)"#
    private static let units = #"(?!\s?(?:cl|ml|dl|l|lt|g|gr|grs|kg|oz|lb|cm|mm|uds?|unid\w*|pcs?|pieces|piezas|pax|pers\w*|personas|people|min|h|hrs|º|°|%|a[ñn]os|months?|meses|d[ií]as|days|quesos|stagioni|formaggi)\b)"#

    // NSRegularExpression is documented as thread safe.
    private static let explicitPrice = regex(
        "(?<![\\d.,+])(?:(\(symbolsBefore))\\s?(\(number))(?![\\d])|(\(number))\\s?(\(symbolsAfter))(?![\\p{L}\\d]))"
    )
    private static let decimalPrice = regex("(?<![\\d.,+/\\p{L}])(\\d{1,4}\\s?[.,]\\s?\\d{1,2})(?![\\d.,/])\(units)(\\s?[ECe](?![\\p{L}\\d]))?")
    private static let dashPrice = regex(#"(?<![\d.,+])(\d{1,4})\s?[.,]\s?[-–—](?!\d)"#)
    private static let trailingInteger = regex(#"(?:^|[\s.…·_–—-])(\d{1,3}(?:[.,]\d{3})*)\s*$"#)
    private static let confusedDigits = regex(#"(?<![\p{L}\d])([\dOolI]{1,3}[.,][\dOolI]{1,2})\s?(€|£|\$)"#)
    private static let supplement = regex(#"(?:\+\s?|\b(?:supl(?:emento)?|supplement|extra|add)\.?\s*(?:de\s*)?)$"#)
    private static let leaders = regex(#"(?:\s*[.·•…_・*]\s*){3,}[+*ャ]*|\s*…+\s*|[-–—_]{3,}"#)
    private static let unreadableTail = regex(#"(?:[.·•…_・*ャ]\s*){3,}\s*(\S{0,3}\d\S{0,5})\s*$"#)
    private static let edgeSeparators = regex(#"^[\s.,:;·•…_|/–—-]+|[\s,:;·•…_|/+–—-]+$"#)
    private static let marketNotes = MenuLexicon.marketPrice.map { regex($0) }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // Patterns are compile-time constants covered by tests.
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// - Parameter allowsBareInteger: Accept a final number such as "Burger 12" when the menu is known to print prices that way.
    public static func parse(_ rawText: String, allowsBareInteger: Bool = false) -> Result {
        var isUncertain = false
        // Leaders go first: "Tomate......7,50" would otherwise hide where the number starts.
        let text = replace(leaders, in: repairDigits(in: rawText, didRepair: &isUncertain), with: "  ")
        let source = text as NSString
        var found: [(range: NSRange, price: Price)] = []

        func overlapsFound(_ range: NSRange) -> Bool {
            found.contains { NSIntersectionRange($0.range, range).length > 0 }
        }
        func isSupplement(_ range: NSRange) -> Bool {
            let prefix = source.substring(to: range.location)
            return supplement.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)) != nil
        }

        let whole = NSRange(location: 0, length: source.length)
        for match in explicitPrice.matches(in: text, range: whole) where !isSupplement(match.range) {
            let isPrefix = match.range(at: 1).location != NSNotFound
            let symbol = source.substring(with: match.range(at: isPrefix ? 1 : 4))
            guard let amount = decimal(from: source.substring(with: match.range(at: isPrefix ? 2 : 3))) else { continue }
            let currency = currency(for: symbol)
            found.append((match.range, Price(amount: amount, currencyCode: currency.code, symbol: currency.symbol)))
        }
        for match in dashPrice.matches(in: text, range: whole) where !overlapsFound(match.range) && !isSupplement(match.range) {
            guard let amount = decimal(from: source.substring(with: match.range(at: 1))) else { continue }
            found.append((match.range, Price(amount: amount)))
        }
        for match in decimalPrice.matches(in: text, range: whole) where !overlapsFound(match.range) && !isSupplement(match.range) && !isInsideParentheses(match.range, in: source) {
            guard let amount = decimal(from: source.substring(with: match.range(at: 1))) else { continue }
            if match.range(at: 2).location != NSNotFound { isUncertain = true }
            found.append((match.range, Price(amount: amount)))
        }
        if found.isEmpty, allowsBareInteger, let match = trailingInteger.firstMatch(in: text, range: whole), !isSupplement(match.range(at: 1)) {
            let digits = source.substring(with: match.range(at: 1))
            if let value = Int(digits.filter(\.isNumber)), value > 0, !digits.hasPrefix("0") {
                found.append((match.range(at: 1), Price(amount: Decimal(value))))
            }
        }

        found.sort { $0.range.location < $1.range.location }

        guard let first = found.first, let last = found.last else {
            for pattern in marketNotes {
                if let match = pattern.firstMatch(in: text, range: whole) {
                    let name = source.replacingCharacters(in: match.range, with: " ")
                    return Result(text: clean(name), trailingText: nil, prices: [], note: source.substring(with: match.range).trimmingCharacters(in: .whitespaces), isUncertain: false)
                }
            }
            return Result(text: clean(text), trailingText: nil, prices: [], note: nil, isUncertain: false)
        }

        var name = clean(source.substring(to: first.range.location))
        var prices = found.map(\.price)

        if found.count > 1 {
            var cursor = first.range.location + first.range.length
            if let (remaining, label) = splitTrailingLabel(from: name) {
                name = remaining
                prices[0].label = label
            }
            for index in 1..<found.count {
                let between = clean(source.substring(with: NSRange(location: cursor, length: max(0, found[index].range.location - cursor))))
                if !between.isEmpty, between.count <= 24 { prices[index].label = between }
                cursor = found[index].range.location + found[index].range.length
            }
        }

        var trailing: String? = clean(source.substring(from: last.range.location + last.range.length))
        if let tail = trailing {
            // A drawn euro sign is sometimes read as one foreign character: "7,00モ".
            let isMisreadSymbol = tail.count == 1 && !tail.contains { $0.isUppercase || $0.isLowercase }
            if tail.isEmpty || isMisreadSymbol || !tail.contains(where: \.isLetter) {
                trailing = nil
            } else if tail.count <= 12, ["kg", "kilo", "100g", "100 g", "100gr", "persona", "pers", "p p", "pp", "unidad", "ud", "each", "ea"].contains(TextNormalizer.fold(tail)) {
                if prices.count == 1 { prices[0].label = "/ " + tail.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) }
                trailing = nil
            } else if found.count > 1 || name.isEmpty == false, isPriceLabel(tail), prices.count > 1, prices[0].label == nil {
                // "6€ media · 11€ ración": labels follow their price.
                for index in prices.indices { prices[index].label = index + 1 < prices.count ? prices[index + 1].label : tail }
                trailing = nil
            }
        }
        return Result(text: name, trailingText: trailing, prices: prices, note: nil, isUncertain: isUncertain)
    }

    /// Splits off a final token that sits where a price belongs but cannot be read as one, such as "Tomate ..... 7S0C".
    static func removingUnreadableTail(from text: String) -> String? {
        let source = text as NSString
        guard !parse(text).hasPrice, let match = unreadableTail.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else { return nil }
        return clean(source.substring(to: match.range.location))
    }

    /// True for a short fragment that is mostly digits yet not a valid price, such as "B.9oC" or "1450C".
    static func looksLikeGarbledPrice(_ text: String) -> Bool {
        let compact = text.filter { !$0.isWhitespace }
        guard (2...7).contains(compact.count), !isPriceOnly(text) else { return false }
        let numeric = compact.count { $0.isNumber || ".,€£$oO".contains($0) }
        return compact.contains(where: \.isNumber) && Double(numeric) / Double(compact.count) >= 0.55
    }

    /// True for a line holding nothing but prices, including a bare "12".
    public static func isPriceOnly(_ text: String) -> Bool {
        let result = parse(text, allowsBareInteger: true)
        guard result.hasPrice else { return false }
        let rest = result.text
        return rest.isEmpty || isPriceLabel(rest) || !rest.contains(where: \.isLetter)
    }

    /// The price inside a fragment such as "17 $66", where a drawn icon was read as stray characters.
    static func priceBesideNoise(in text: String) -> String? {
        let source = text as NSString
        let matches = explicitPrice.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard matches.count == 1, let match = matches.first else { return nil }
        let rest = source.replacingCharacters(in: match.range, with: " ")
        let isLabel = isPriceLabel(rest.trimmingCharacters(in: .whitespaces))
        return rest.contains(where: { !$0.isWhitespace }) && !isLabel && rest.count(where: \.isLetter) <= 2 ? source.substring(with: match.range) : nil
    }

    static func isPriceLabel(_ text: String) -> Bool {
        let folded = TextNormalizer.fold(text)
        return MenuLexicon.priceLabels.contains(folded) || MenuLexicon.priceLabels.contains(text.lowercased().trimmingCharacters(in: .whitespaces))
    }

    /// Removes dot leaders and dangling separators left around a dish name.
    static func clean(_ text: String) -> String {
        var result = replace(leaders, in: text, with: " ")
        result = replace(edgeSeparators, in: result, with: "")
        while result.hasSuffix(" .") { result = String(result.dropLast(2)) }
        while result.hasSuffix("."), result.filter({ $0 == "." }).count > 1, result.hasSuffix("..") || result.hasSuffix(" .") { result = String(result.dropLast()).trimmingCharacters(in: .whitespaces) }
        return result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func replace(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: template)
    }

    private static func splitTrailingLabel(from name: String) -> (String, String)? {
        let words = name.split(separator: " ").map(String.init)
        for count in [2, 1] where words.count > count {
            let label = words.suffix(count).joined(separator: " ")
            if isPriceLabel(label) {
                return (clean(words.dropLast(count).joined(separator: " ")), label)
            }
        }
        return isPriceLabel(name) ? ("", name) : nil
    }

    private static func isInsideParentheses(_ range: NSRange, in source: NSString) -> Bool {
        let before = source.substring(to: range.location)
        guard let open = before.lastIndex(of: "(") else { return false }
        if let close = before.lastIndex(of: ")"), close > open { return false }
        return source.substring(from: range.location + range.length).contains(")")
    }

    /// Restores letters that OCR confuses with digits, only next to a currency symbol.
    private static func repairDigits(in text: String, didRepair: inout Bool) -> String {
        let source = text as NSString
        guard let match = confusedDigits.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else { return text }
        let token = source.substring(with: match.range(at: 1))
        guard token.contains(where: \.isLetter), token.contains(where: \.isNumber) else { return text }
        didRepair = true
        let repaired = token.map { character -> Character in
            switch character {
            case "O", "o": "0"
            case "l", "I": "1"
            default: character
            }
        }
        return source.replacingCharacters(in: match.range(at: 1), with: String(repaired))
    }

    static func decimal(from token: String) -> Decimal? {
        var digits = token.filter { !$0.isWhitespace }
        let lastDot = digits.lastIndex(of: "."), lastComma = digits.lastIndex(of: ",")
        if let lastDot, let lastComma {
            let grouping: Character = lastDot > lastComma ? "," : "."
            digits.removeAll { $0 == grouping }
        } else if let separator = lastDot ?? lastComma {
            let decimals = digits.distance(from: separator, to: digits.endIndex) - 1
            if decimals == 3 { digits.removeAll { $0 == "." || $0 == "," } }
        }
        digits = digits.replacing(",", with: ".")
        guard let value = Decimal(string: digits, locale: Locale(identifier: "en_US_POSIX")), value >= 0 else { return nil }
        return value
    }

    static func currency(for symbol: String) -> (code: String?, symbol: String?) {
        switch symbol.uppercased() {
        case "€", "EUR", "EURO", "EUROS": ("EUR", nil)
        case "£", "GBP": ("GBP", nil)
        case "US$", "USD": ("USD", nil)
        case "MX$": ("MXN", nil)
        case "R$": ("BRL", nil)
        case "A$": ("AUD", nil)
        case "C$": ("CAD", nil)
        case "S/", "S/.": ("PEN", nil)
        case "CHF": ("CHF", nil)
        // Francs were printed "fr." in several countries, so the currency stays open.
        case "FR", "FR.", "FRS", "FRS.": (nil, "fr.")
        case "₩": ("KRW", nil)
        case "₹": ("INR", nil)
        case "₺": ("TRY", nil)
        case "฿": ("THB", nil)
        case "₫": ("VND", nil)
        case "円": ("JPY", nil)
        case "元": ("CNY", nil)
        case "SEK": ("SEK", nil)
        case "NOK": ("NOK", nil)
        case "DKK": ("DKK", nil)
        case "PLN", "ZŁ": ("PLN", nil)
        case "LEI": ("RON", nil)
        case "KČ": ("CZK", nil)
        case "FT": ("HUF", nil)
        // Dollars, yen/yuan and krone symbols are shared between countries, so keep what was printed.
        default: (nil, symbol)
        }
    }
}
