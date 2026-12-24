import Foundation
import Testing
@testable import MenuCore

@Suite("Price extraction")
struct PriceParserTests {
    @Test("Reads common price formats", arguments: [
        ("Croquetas de jamón ibérico — 9.50€", "Croquetas de jamón ibérico", "9.5", "EUR"),
        ("Solomillo de ternera ........ 24 €", "Solomillo de ternera", "24", "EUR"),
        ("Fish & Chips £12.95", "Fish & Chips", "12.95", "GBP"),
        ("€ 7,00 Bruschetta", "", "7", "EUR"),
        ("Chuletón 1.250,00 €", "Chuletón", "1250", "EUR"),
        ("Bibimbap ₩12,000", "Bibimbap", "12000", "KRW"),
        ("Ceviche S/ 38.00", "Ceviche", "38", "PEN"),
        ("Tortilla 8,-", "Tortilla", "8", nil),
        ("Pan con tomate … 3,20", "Pan con tomate", "3.2", nil),
    ] as [(String, String, String, String?)])
    func formats(input: String, name: String, amount: String, currency: String?) {
        let result = PriceParser.parse(input)
        #expect(result.prices.map(\.amount) == [Decimal(string: amount)!])
        #expect(result.prices.first?.currencyCode == currency)
        #expect(result.text == name)
    }

    @Test("Keeps an ambiguous dollar sign as printed")
    func dollars() {
        let price = PriceParser.parse("Clam chowder $9").prices.first
        #expect(price?.currencyCode == nil)
        #expect(price?.symbol == "$")
    }

    @Test("Never mistakes quantities, years or supplements for prices", arguments: [
        "Coca-Cola 33 cl", "Gyozas 6 uds", "Pizza 4 quesos", "Rioja Reserva 2019", "Pan sin gluten (+1,50€)", "Suplemento de trufa supl. 3€", "Chuletón 1,2 kg", "Cerveza 0,5 l",
    ])
    func nonPrices(input: String) {
        #expect(PriceParser.parse(input).prices.isEmpty)
    }

    @Test("Bare integers need permission")
    func bareIntegers() {
        #expect(PriceParser.parse("Cheeseburger 14").prices.isEmpty)
        let result = PriceParser.parse("Cheeseburger 14", allowsBareInteger: true)
        #expect(result.text == "Cheeseburger")
        #expect(result.prices.map(\.amount) == [14])
    }

    @Test("Separates portion sizes")
    func portions() {
        let result = PriceParser.parse("Jamón ibérico ½ ración 12,00€ ración 21,00€")
        #expect(result.text == "Jamón ibérico")
        #expect(result.prices.map(\.label) == ["½ ración", "ración"])
        #expect(result.prices.map(\.amount) == [12, 21])
    }

    @Test("Recognises market prices", arguments: ["Lubina salvaje S/M", "Bogavante según mercado", "Lobster market price"])
    func marketPrice(input: String) {
        let result = PriceParser.parse(input)
        #expect(result.prices.isEmpty)
        #expect(result.note != nil)
    }

    @Test("Flags repaired digits instead of trusting them silently")
    func repairs() {
        let result = PriceParser.parse("Gazpacho 6,5O€")
        #expect(result.prices.map(\.amount) == [Decimal(string: "6.5")!])
        #expect(result.isUncertain)
    }

    @Test func priceOnlyLines() {
        #expect(PriceParser.isPriceOnly("12,50 €"))
        #expect(PriceParser.isPriceOnly("14"))
        #expect(!PriceParser.isPriceOnly("Tarta 5€"))
        #expect(!PriceParser.isPriceOnly("Tarta"))
    }
}
