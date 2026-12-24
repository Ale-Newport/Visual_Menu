import CoreGraphics
import Foundation
import Vision

public enum FoodVerdict: Sendable, Equatable {
    case food, notFood, unknown
}

public protocol FoodVerifying: Sendable {
    func verdict(for image: CGImage) async -> FoodVerdict
}

/// Looks at the pixels before a found photo is shown, because titles alone can lie.
///
/// Being food is not enough: a live prawn on the seabed is "seafood" too. The picture has to show something served,
/// which in practice means tableware, or unmistakable cooked food with no sign of nature around it.
public struct VisionFoodVerifier: FoodVerifying {
    public init() {}

    public func verdict(for image: CGImage) async -> FoodVerdict {
        guard let labels = try? await ClassifyImageRequest().perform(on: image), !labels.isEmpty else { return .unknown }
        return Self.verdict(labels: Dictionary(labels.map { ($0.identifier, Double($0.confidence)) }, uniquingKeysWith: max))
    }

    static func verdict(labels: [String: Double]) -> FoodVerdict {
        func strongest(_ names: [String]) -> Double { names.compactMap { labels[$0] }.max() ?? 0 }
        let food = strongest(["food", "drink"])
        let served = strongest(["tableware", "plate", "bowl", "cookware"])
        let nature = strongest(["animal", "underwater", "coral_reef", "seashell", "rocks", "plant", "straw_hay", "illustrations", "document", "diagram", "map"])
        if nature >= 0.3, nature > served { return .notFood }
        if served >= 0.3, food >= 0.12 { return .food }
        if food >= 0.7 { return .food }
        return food < 0.12 && served < 0.3 ? .notFood : .unknown
    }
}
