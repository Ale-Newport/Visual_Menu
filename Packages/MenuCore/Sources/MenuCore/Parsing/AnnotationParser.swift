import Foundation

/// The menu's own key explaining its allergen and dietary codes.
struct AnnotationLegend: Equatable, Sendable {
    var allergens: [String: Allergen] = [:]
    var diets: [String: DietaryMark] = [:]
    var isEmpty: Bool { allergens.isEmpty && diets.isEmpty }

    mutating func merge(_ other: AnnotationLegend) {
        allergens.merge(other.allergens) { current, _ in current }
        diets.merge(other.diets) { current, _ in current }
    }
}

/// Reads codes such as "(V)", "GF" or "1,3,7" and the legend that explains them.
enum AnnotationParser {
    struct Codes: Equatable {
        var text: String
        var codes: [String]
        var symbols: [DietaryMark]
    }

    private static let legendEntry = try! NSRegularExpression(
        pattern: #"(?:^|[\s,;·|/(])\(?([\p{L}]{1,3}|\d{1,2}|\*+)\)?\s*[.:=)\-–]?\s*([\p{L}][\p{L} ]{2,40}?)(?=\s*(?:$|[,;·|/.)]|\s\(?(?:\d{1,2}|[A-Z]{1,2})\)?\s*[.:=)\-–]?\s*\p{L}{3}))"#
    )
    private static let bracketed = try! NSRegularExpression(pattern: #"[(\[]\s*([^()\[\]]{1,40}?)\s*[)\]]"#)
    private static let trailingNumbers = try! NSRegularExpression(pattern: #"(?:^|\s)(\d{1,2}(?:\s?[,·.\-]\s?\d{1,2}){2,})\s*$"#)
    private static let trailingCode = try! NSRegularExpression(pattern: #"\s(VG|VE|GF|SG|DF|VGN|Ⓥ)$"#)

    /// Reads "1. Gluten 2. Crustáceos" or "(V) Vegetarian" and returns the codes it defines.
    static func legend(in text: String) -> AnnotationLegend {
        var legend = AnnotationLegend()
        let source = text as NSString
        for match in legendEntry.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let code = source.substring(with: match.range(at: 1)).lowercased()
            let meaning = TextNormalizer.fold(source.substring(with: match.range(at: 2)))
            if let allergen = allergen(named: meaning) {
                legend.allergens[code] = allergen
            } else if let diet = MenuLexicon.dietaryNames[meaning] {
                legend.diets[code] = diet
            }
        }
        return legend
    }

    static func allergen(named folded: String) -> Allergen? {
        if let exact = MenuLexicon.allergenNames[folded] { return exact }
        for prefix in ["contiene ", "contains ", "contient "] where folded.hasPrefix(prefix) {
            return MenuLexicon.allergenNames[String(folded.dropFirst(prefix.count))]
        }
        return nil
    }

    /// Separates printed codes from the dish text they are attached to.
    static func extractCodes(from text: String) -> Codes {
        var result = Codes(text: text, codes: [], symbols: [])
        for (symbol, mark) in MenuLexicon.symbolMarks where result.text.contains(symbol) {
            result.symbols.append(mark)
            result.text.removeAll { $0 == symbol }
        }
        let source = result.text as NSString
        var removals: [NSRange] = []
        for match in bracketed.matches(in: result.text, range: NSRange(location: 0, length: source.length)) {
            let content = source.substring(with: match.range(at: 1))
            if let codes = codeList(content) {
                result.codes += codes
                removals.append(match.range)
            }
        }
        for range in removals.reversed() {
            result.text = (result.text as NSString).replacingCharacters(in: range, with: " ")
        }
        for pattern in [trailingNumbers, trailingCode] {
            let current = result.text as NSString
            if let match = pattern.firstMatch(in: result.text, range: NSRange(location: 0, length: current.length)) {
                let content = current.substring(with: match.range(at: 1))
                result.codes += content.split { !$0.isLetter && !$0.isNumber }.map { $0.lowercased() }
                result.text = current.replacingCharacters(in: match.range, with: "")
            }
        }
        var trimmed = result.text.trimmingCharacters(in: .whitespaces)
        while trimmed.hasSuffix("*") {
            trimmed.removeLast()
            result.codes.append("*")
        }
        result.text = trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return result
    }

    static func interpret(_ codes: [String], legend: AnnotationLegend) -> (diets: [DietaryMark], allergens: [Allergen], unexplained: [String]) {
        var diets: [DietaryMark] = [], allergens: [Allergen] = [], unexplained: [String] = []
        for code in codes {
            if let allergen = legend.allergens[code] {
                if !allergens.contains(allergen) { allergens.append(allergen) }
            } else if let diet = legend.diets[code] ?? MenuLexicon.conventionalMarks[code] {
                if !diets.contains(diet) { diets.append(diet) }
            } else if !unexplained.contains(code) {
                unexplained.append(code)
            }
        }
        return (diets, allergens, unexplained)
    }

    private static func codeList(_ content: String) -> [String]? {
        let folded = TextNormalizer.fold(content)
        if MenuLexicon.conventionalMarks[folded] != nil { return [folded] }
        let parts = content.split { ",;/·.- ".contains($0) }.map(String.init)
        guard !parts.isEmpty else { return nil }
        if parts.allSatisfy({ part in Int(part).map { (1...20).contains($0) } ?? false }) {
            // "(6)" may be a piece count, so a lone number needs to look like an allergen code.
            return parts.count > 1 || content.count <= 2 ? parts : nil
        }
        let looksLikeCodes = parts.allSatisfy { $0.count <= 2 && $0 == $0.uppercased() && $0.contains(where: \.isLetter) }
        return looksLikeCodes ? parts.map { $0.lowercased() } : nil
    }
}
