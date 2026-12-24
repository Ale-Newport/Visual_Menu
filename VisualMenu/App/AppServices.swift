import Foundation
import MenuCore
import Observation
import SwiftData
import SwiftUI

/// Builds and holds the parts of the app. Views receive it through the environment.
@Observable
final class AppServices {
    let settings: AppSettings
    let library: MenuLibrary
    let photos: DishPhotos
    let scanner: MenuScanner
    let client: any HTTPClient
    let container: ModelContainer

    init(container: ModelContainer, folder: URL, settings: AppSettings, configuration: AppConfiguration = .current, client: (any HTTPClient)? = nil) {
        self.container = container
        self.settings = settings
        scanner = MenuScanner()
        library = MenuLibrary(context: container.mainContext, files: PageFiles(root: folder.appending(path: "Menus")))
        let client = client ?? NetworkClient(appVersion: configuration.version, contact: configuration.contact)
        self.client = client
        let store = ImageStore(directory: folder.appending(path: "DishPhotos"))
        let resolver = ImageResolver(
            store: store, client: client,
            providers: [WikimediaProvider(client: client), OpenverseProvider(client: client)],
            generator: configuration.imageAPI.map { BackendImageGenerator(client: client, baseURL: $0) },
            indexURL: folder.appending(path: "DishPhotos/index.json")
        )
        photos = DishPhotos(resolver: resolver, store: store, personalFolder: folder.appending(path: "PersonalPhotos"), settings: settings)
    }

    static func live() -> AppServices {
        let folder = URL.applicationSupportDirectory.appending(path: "VisualMenu")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let schema = Schema([MenuRecord.self, DishRecord.self, CorrectionRecord.self])
        let settings = AppSettings()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-freshStore") {
            let folder = URL.temporaryDirectory.appending(path: "Fresh-\(UUID().uuidString)")
            let container = try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            return AppServices(container: container, folder: folder, settings: settings)
        }
        #endif
        let store = folder.appending(path: "Library.store")
        let container: ModelContainer
        do {
            container = try ModelContainer(for: schema, configurations: ModelConfiguration(url: store))
        } catch {
            // Keep the unreadable library aside instead of deleting it, and start with an empty one.
            let backup = folder.appending(path: "Library-\(Int(Date.now.timeIntervalSince1970)).unreadable")
            try? FileManager.default.moveItem(at: store, to: backup)
            // The journal can hold the latest changes, so it stays with the file it belongs to.
            for suffix in ["-wal", "-shm"] { try? FileManager.default.moveItem(at: URL(filePath: store.path + suffix), to: URL(filePath: backup.path + suffix)) }
            container = (try? ModelContainer(for: schema, configurations: ModelConfiguration(url: store)))
                ?? (try! ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        }
        return AppServices(container: container, folder: folder, settings: settings)
    }

    /// Clears downloaded pictures. Menus, corrections and the person's own photos stay.
    func clearDownloadedPhotos() async {
        await photos.clearDownloads()
        for dish in (try? container.mainContext.fetch(FetchDescriptor<DishRecord>())) ?? [] where dish.image.map({ $0.source != .personal }) ?? false {
            dish.image = nil
        }
        try? container.mainContext.save()
    }
}
