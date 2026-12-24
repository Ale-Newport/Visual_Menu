import MenuCore
import SwiftData
import SwiftUI

@main
struct VisualMenuApp: App {
    @State private var services = AppServices.live()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(services)
                .modelContainer(services.container)
        }
    }
}

/// One navigation stack per window.
struct RootView: View {
    @Environment(AppServices.self) private var services
    @State private var path = NavigationPath()
    @State private var capture = CaptureFlow()
    @State private var launch = LaunchRequest.shared

    var body: some View {
        NavigationStack(path: $path) {
            HomeView(capture: capture)
                .navigationDestination(for: MenuRecord.self) { MenuView(menu: $0) }
                .navigationDestination(for: HomeDestination.self) { destination in
                    switch destination {
                    case .favorites: FavoritesView()
                    }
                }
        }
        .captureFlow(capture) { menu in
            path = NavigationPath([menu])
        }
        .task {
            // The first recognition loads a model; doing it now makes the first scan feel instant.
            await services.scanner.prewarm()
        }
        .onChange(of: services.settings.imagePolicy) {
            // Dishes without a picture deserve another look once more sources are allowed.
            services.photos.reconsiderMissing()
        }
        .onChange(of: launch.wantsCamera, initial: true) {
            guard launch.wantsCamera else { return }
            launch.wantsCamera = false
            capture.begin(.camera)
        }
    }
}

enum HomeDestination: Hashable { case favorites }
