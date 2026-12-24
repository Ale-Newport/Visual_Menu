import AppIntents
import Observation

/// Lets Siri, Spotlight, the Action button and Shortcuts open straight into the camera.
struct ScanMenuIntent: AppIntent {
    static let title: LocalizedStringResource = "Scan a Menu"
    static let description = IntentDescription("Opens the camera to scan a restaurant menu.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor
    func perform() async throws -> some IntentResult {
        LaunchRequest.shared.wantsCamera = true
        return .result()
    }
}

struct VisualMenuShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ScanMenuIntent(), phrases: ["Scan a menu with \(.applicationName)", "Scan a \(.applicationName)"], shortTitle: "Scan Menu", systemImageName: "text.viewfinder")
    }
}

/// Carries a request from outside the interface to the window that opens.
@Observable
final class LaunchRequest {
    static let shared = LaunchRequest()
    var wantsCamera = false
}
