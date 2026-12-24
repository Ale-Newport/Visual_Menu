import Foundation
import MenuCore
import Observation

/// Choices the person makes in Settings.
@Observable
final class AppSettings {
    enum GenerationConsent: String { case notAsked, granted, declined }

    @ObservationIgnored private let defaults: UserDefaults

    /// Looks for dish photos on Wikimedia and Openverse. Dish names are the only thing sent.
    var usesOnlinePhotos: Bool { didSet { defaults.set(usesOnlinePhotos, forKey: Key.onlinePhotos) } }
    var generationConsent: GenerationConsent { didSet { defaults.set(generationConsent.rawValue, forKey: Key.consent) } }
    var usesListLayout: Bool { didSet { defaults.set(usesListLayout, forKey: Key.listLayout) } }

    let isGenerationConfigured: Bool

    private enum Key {
        static let onlinePhotos = "onlinePhotos", consent = "generationConsent", listLayout = "listLayout"
    }

    init(defaults: UserDefaults = .standard, isGenerationConfigured: Bool = AppConfiguration.current.imageAPI != nil) {
        self.defaults = defaults
        self.isGenerationConfigured = isGenerationConfigured
        defaults.register(defaults: [Key.onlinePhotos: true])
        usesOnlinePhotos = defaults.bool(forKey: Key.onlinePhotos)
        generationConsent = defaults.string(forKey: Key.consent).flatMap(GenerationConsent.init) ?? .notAsked
        usesListLayout = defaults.bool(forKey: Key.listLayout)
    }

    var imagePolicy: ImagePolicy {
        ImagePolicy(allowsOnlineSearch: usesOnlinePhotos, allowsGeneration: isGenerationConfigured && generationConsent == .granted)
    }
}
