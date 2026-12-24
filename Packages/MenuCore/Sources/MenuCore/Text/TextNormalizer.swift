import Foundation

/// Text folding shared by parsing, dish matching and duplicate detection.
public enum TextNormalizer {
    /// Lowercased, diacritic-free text with punctuation collapsed to single spaces.
    public static func fold(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var result = ""
        result.reserveCapacity(folded.count)
        var pendingSpace = false
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                if pendingSpace, !result.isEmpty { result.append(" ") }
                pendingSpace = false
                result.unicodeScalars.append(scalar)
            } else if scalar != "'" && scalar != "’" {
                pendingSpace = true
            } else {
                // "d'agneau" and "l'ail" should split into separate words.
                pendingSpace = true
            }
        }
        return result
    }

    public static func tokens(_ text: String) -> [String] {
        fold(text).split(separator: " ").map(String.init)
    }

    /// Words that carry culinary meaning: no articles, prepositions or menu marketing.
    public static func contentTokens(_ text: String) -> [String] {
        tokens(text).filter { !stopwords.contains($0) && !marketing.contains($0) && Int($0) == nil && $0.count > 1 }
    }

    /// A crude singular, enough to equate "croquetas" with "croqueta" and "tacos" with "taco".
    public static func stem(_ token: String) -> String {
        guard token.count > 3 else { return token }
        if token.hasSuffix("ies"), token.count > 4 { return String(token.dropLast(3)) + "y" }
        if token.hasSuffix("ces") { return String(token.dropLast(3)) + "z" }
        if token.hasSuffix("ones") || token.hasSuffix("ores") || token.hasSuffix("ales") || token.hasSuffix("anes") || token.hasSuffix("ines") {
            return String(token.dropLast(2))
        }
        if token.hasSuffix("s"), !token.hasSuffix("ss") { return String(token.dropLast()) }
        return token
    }

    /// Normalised similarity in 0...1 based on edit distance.
    public static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let a = Array(lhs), b = Array(rhs)
        if a == b { return 1 }
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return 1 - Double(previous[b.count]) / Double(max(a.count, b.count))
    }

    static let stopwords: Set<String> = [
        // Spanish, Portuguese, Italian
        "de", "del", "la", "el", "los", "las", "con", "y", "e", "a", "al", "en", "sobre", "un", "una", "su", "sus", "por", "para", "o",
        "da", "do", "dos", "das", "com", "ao", "di", "della", "dei", "alla", "al", "il", "lo", "gli", "le", "ai", "agli", "con",
        // English
        "the", "with", "and", "of", "in", "on", "an", "our", "or", "served", "style", "topped",
        // French, German, Catalan
        "au", "aux", "et", "des", "du", "les", "sur", "sa", "avec", "mit", "und", "im", "auf", "amb", "i", "d", "l",
    ]

    static let marketing: Set<String> = [
        "casero", "casera", "caseros", "caseras", "homemade", "nuestro", "nuestra", "nuestros", "nuestras", "tradicional", "traditional",
        "abuela", "especial", "special", "famoso", "famosa", "famosos", "famosas", "famous", "autentico", "autentica", "authentic", "classic",
        "clasico", "clasica", "deliciosa", "delicioso", "delicious", "chef", "casa", "house", "fresh", "fresco", "fresca", "frescos", "frescas",
        "racion", "media", "tapa", "unidad", "uds", "ud", "pcs", "pieces", "piezas", "maison", "original", "gourmet", "artesano", "artesana", "artesanal",
    ]
}
