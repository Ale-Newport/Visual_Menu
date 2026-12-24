import Foundation

/// Splits a printed description into the things it mentions. Every item is a piece of the original text.
public enum StatedIngredients {
    public static func extract(from details: String?) -> [String] {
        guard let details else { return [] }
        let separators = /\s*[,;·•\/]\s*|\s+(?:y|e|and|con|with|et|avec|und|mit)\s+/.ignoresCase()
        let filler = /^(?:servido|servida|acompañado|acompañada|served|on|in|a|an|the|un|una|el|la|los|las|de|del|sobre|en|nuestro|nuestra|our)\s+/.ignoresCase()
        var seen = Set<String>()
        let parts = details.replacing(/[.()]/, with: ",").split(separator: separators).map { part in
            var text = part.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            while let match = text.prefixMatch(of: filler) { text = String(text[match.range.upperBound...]) }
            return text
        }.filter { (3...40).contains($0.count) && $0.split(separator: " ").count <= 4 && seen.insert(TextNormalizer.fold($0)).inserted }
        // A single fragment is a phrase, not a list.
        return parts.count >= 2 ? Array(parts.prefix(10)) : []
    }
}
