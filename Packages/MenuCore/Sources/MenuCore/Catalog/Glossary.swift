import Foundation

/// Explains single words printed on a menu: ingredients, cuts, sauces and ways of cooking.
///
/// This is what the app says about a dish it does not know. It only ever explains words that are really there.
public struct Glossary: Sendable {
    public struct Entry: Hashable, Sendable {
        /// The word as the menu prints it.
        public var word: String
        public var meaning: String
    }

    private struct Term: Sendable {
        var words: [String]
        var english: String
        var spanish: String
    }

    private let terms: [Term]
    private let longest: Int

    public static let shared = Glossary()

    init() {
        let lines = (Bundle.module.url(forResource: "glossary", withExtension: "psv").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "").split(separator: "\n")
        terms = lines.filter { !$0.hasPrefix("#") }.flatMap { line -> [Term] in
            let fields = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count == 3 else { return [] }
            return fields[0].split(separator: ";").map { Term(words: Self.words(in: String($0)).map(\.folded), english: fields[1], spanish: fields[2]) }
        }
        longest = terms.map(\.words.count).max() ?? 1
    }

    var count: Int { terms.count }
    var duplicates: [String] { Dictionary(grouping: terms) { $0.words.joined(separator: " ") }.filter { $1.count > 1 }.keys.sorted() }

    private static func words(in text: String) -> [(printed: String, folded: String)] {
        text.split { !$0.isLetter && $0 != "'" }.map { (String($0), TextNormalizer.fold(String($0))) }
    }

    /// Meanings in reading order, the dish's name before its description. Words the reader already uses are left out.
    public func entries(in name: String, details: String?, language: String, limit: Int = 5) -> [Entry] {
        var result: [Entry] = []
        var seen = Set<String>()
        for text in [name, details ?? ""] {
            let words = Self.words(in: text)
            var index = 0
            while index < words.count {
                var step = 1
                for length in stride(from: min(longest, words.count - index), to: 0, by: -1) {
                    let slice = words[index ..< index + length]
                    guard let term = terms.first(where: { $0.words == slice.map(\.folded) }) else { continue }
                    step = length
                    let meaning = language == "es" ? term.spanish : term.english
                    let printed = slice.map(\.printed).joined(separator: " ")
                    // "Chorizo: chorizo" helps nobody.
                    if !meaning.isEmpty, TextNormalizer.fold(meaning) != TextNormalizer.fold(printed), seen.insert(meaning).inserted {
                        result.append(Entry(word: printed, meaning: meaning))
                    }
                    break
                }
                index += step
            }
        }
        return Array(result.prefix(limit))
    }
}
