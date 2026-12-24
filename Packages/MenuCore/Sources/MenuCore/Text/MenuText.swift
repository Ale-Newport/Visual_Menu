import Foundation

/// Presentation helpers for text that belongs to the menu.
public enum MenuText {
    /// Shows "PULPO A LA GALLEGA" as "Pulpo a la gallega". The stored text keeps its capitals.
    public static func display(_ text: String) -> String {
        let letters = text.filter(\.isLetter)
        guard letters.count > 4, !letters.contains(where: \.isLowercase) else { return text }
        let lowered = text.lowercased()
        guard let first = lowered.firstIndex(where: \.isLetter) else { return lowered }
        return lowered.replacingCharacters(in: first...first, with: lowered[first].uppercased())
    }

    public static func isBeverageSection(_ title: String) -> Bool {
        TextNormalizer.tokens(title).contains(where: MenuLexicon.drinkSectionWords.contains)
    }
}

extension Price {
    /// Formats the printed amount for the reader's region without converting it.
    public func formatted(locale: Locale = .current) -> String {
        let digits = amount == Decimal(Int(truncating: amount as NSDecimalNumber)) ? 0 : 2
        let precision = NumberFormatStyleConfiguration.Precision.fractionLength(digits)
        if let currencyCode {
            return amount.formatted(.currency(code: currencyCode).precision(precision).locale(locale))
        }
        let number = amount.formatted(.number.precision(precision).locale(locale))
        return symbol.map { "\($0)\(number)" } ?? number
    }
}
