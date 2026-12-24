import MenuCore
import SwiftUI

/// A dish picture that finds itself, fades in, and turns into quiet artwork when there is none.
struct DishPhotoView: View {
    let dish: DishRecord
    /// Longest side to decode, in pixels.
    var pixels = 700

    @Environment(AppServices.self) private var services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picture: UIImage?

    var body: some View {
        let status = services.photos.status[dish.id]
        // A greedy base keeps photos of any shape inside the space the layout gives them.
        Color.clear
            .overlay {
                if let picture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    PlaceholderArt(seed: dish.name, symbol: symbol, isSearching: status == .searching)
                }
            }
            .clipped()
            .contentShape(.rect)
            .task(id: dish.image?.fileName) {
                if dish.image == nil { await services.photos.find(for: dish) }
                guard let image = dish.image else {
                    picture = nil
                    return
                }
                if let ready = services.photos.cached(image, pixels: pixels) {
                    picture = ready
                } else if let loaded = await services.photos.load(image, pixels: pixels) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { picture = loaded }
                }
            }
    }

    private var symbol: String {
        DishSymbol.symbol(name: dish.name, isBeverage: dish.menu?.sections.first { $0.id == dish.sectionID }?.isBeverages ?? false)
    }
}

/// Fallback artwork: an empty plate on a table, tinted per dish so a menu without photos still has rhythm.
struct PlaceholderArt: View {
    let seed: String
    let symbol: String
    var isSearching = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Rectangle().fill(tint.gradient)
                Circle()
                    .fill(.white.opacity(0.92))
                    .frame(width: side * 0.72)
                    .shadow(color: .black.opacity(0.18), radius: side * 0.05, y: side * 0.03)
                Circle()
                    .strokeBorder(.black.opacity(0.07), lineWidth: 1)
                    .frame(width: side * 0.5)
                Image(systemName: symbol)
                    .font(.system(size: side * 0.17, weight: .light))
                    .foregroundStyle(tint.mix(with: .black, by: 0.35))
                    .symbolEffect(.pulse, isActive: isSearching && !reduceMotion)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }

    private var tint: Color {
        let hash = seed.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value }
        return Self.tints[Int(hash % UInt32(Self.tints.count))]
    }

    private static let tints: [Color] = [
        Color(red: 0.55, green: 0.66, blue: 0.58), Color(red: 0.80, green: 0.68, blue: 0.45), Color(red: 0.62, green: 0.67, blue: 0.74),
        Color(red: 0.76, green: 0.58, blue: 0.53), Color(red: 0.60, green: 0.62, blue: 0.48),
    ]
}

/// Picks a symbol from words the menu itself uses.
enum DishSymbol {
    static func symbol(name: String, isBeverage: Bool) -> String {
        let words = Set(TextNormalizer.tokens(name))
        for (symbol, keywords) in table where !words.isDisjoint(with: keywords) { return symbol }
        return isBeverage ? "wineglass" : "fork.knife"
    }

    private static let table: [(String, Set<String>)] = [
        ("cup.and.saucer", ["cafe", "coffee", "te", "tea", "cappuccino", "espresso", "latte", "cortado", "infusion", "chocolate"]),
        ("mug", ["cerveza", "beer", "cana", "lager", "ale"]),
        ("wineglass", ["vino", "wine", "tinto", "blanco", "rosado", "cava", "copa", "sangria"]),
        ("waterbottle", ["agua", "water", "refresco", "zumo", "juice"]),
        ("birthday.cake", ["tarta", "cake", "flan", "helado", "postre", "pudding", "brownie", "mousse", "tiramisu", "cheesecake"]),
        ("fish", ["pescado", "fish", "bacalao", "cod", "salmon", "atun", "tuna", "merluza", "lubina", "dorada", "pulpo", "calamares", "gambas", "marisco", "vieja", "cherne", "sardinas"]),
        ("carrot", ["ensalada", "salad", "verduras", "vegetables", "crema", "gazpacho", "sopa", "soup", "tomate"]),
    ]
}
