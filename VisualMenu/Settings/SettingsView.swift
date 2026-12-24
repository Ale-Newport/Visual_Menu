import MenuCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var photoBytes: Int?
    @State private var pageBytes: Int?
    @State private var isClearingPhotos = false
    @State private var isClearingHistory = false

    var body: some View {
        @Bindable var settings = services.settings
        NavigationStack {
            Form {
                Section {
                    Toggle("Look for Photos Online", isOn: $settings.usesOnlinePhotos)
                } footer: {
                    Text("Sends dish names to Wikimedia and Openverse to find openly licensed photos. Nothing else about your menu leaves this device.")
                }
                if settings.isGenerationConfigured {
                    Section {
                        Toggle("AI Illustrations", isOn: Binding { settings.generationConsent == .granted } set: { settings.generationConsent = $0 ? .granted : .declined })
                    } footer: {
                        Text("For dishes without a photo, sends the dish’s name, description and cuisine to our server and the image model it uses. Results are always marked as AI.")
                    }
                }
                Section {
                    LabeledContent("Dish photos") { size(photoBytes) }
                    LabeledContent("Scanned pages") { size(pageBytes) }
                    Button("Remove Downloaded Photos") { isClearingPhotos = true }
                    Button("Delete All Menus", role: .destructive) { isClearingHistory = true }
                } header: {
                    Text("Storage")
                } footer: {
                    Text("Menus are stored only on this device and in its backups.")
                }
                Section {
                    NavigationLink("Privacy") { PrivacyView() }
                    NavigationLink("Photo Credits") { CreditsView() }
                    if let url = AppConfiguration.current.support { Link("Support", destination: url) }
                    LabeledContent("Version") { Text(verbatim: AppConfiguration.current.version) }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() }.tint(.action) } }
            .confirmationDialog("Remove downloaded photos?", isPresented: $isClearingPhotos, titleVisibility: .visible) {
                Button("Remove Photos", role: .destructive) {
                    Task {
                        await services.clearDownloadedPhotos()
                        await measure()
                    }
                }
            } message: {
                Text("They will be downloaded again when you open a menu. Photos you added stay.")
            }
            .confirmationDialog("Delete all menus?", isPresented: $isClearingHistory, titleVisibility: .visible) {
                Button("Delete All Menus", role: .destructive) {
                    try? services.library.deleteEverything()
                    Task {
                        await services.photos.clearEverything()
                        await measure()
                    }
                }
            } message: {
                Text("Every menu, favorite, correction and photo will be removed from this device. This can’t be undone.")
            }
        }
        .task { await measure() }
    }

    private func size(_ bytes: Int?) -> Text {
        guard let bytes else { return Text(verbatim: "–") }
        return Text(Int64(bytes), format: .byteCount(style: .file))
    }

    private func measure() async {
        photoBytes = await services.photos.downloadedBytes()
        pageBytes = await services.library.files.totalBytes()
    }
}

private struct PrivacyView: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        List {
            Section("On your device") {
                Text("Scanning, reading, translating and explaining menus happen on your device. Menus, scans and favorites are never uploaded.")
                Text("There is no account, no advertising and no tracking.")
            }
            Section("Online") {
                Text("To find photos, the app sends the names of dishes to Wikimedia and Openverse. Like any website, they see your IP address.")
                Text("When you import a link, the app opens that page once without cookies.")
                if services.settings.isGenerationConfigured {
                    Text("AI illustrations are off until you allow them. They send a dish’s name, description and cuisine to our server, which passes them to an image model.")
                }
            }
            Section("Your control") {
                Text("Online photos can be turned off in Settings. Deleting a menu deletes its scans. Deleting the app deletes everything.")
                if let url = AppConfiguration.current.privacyPolicy { Link("Privacy Policy", destination: url) }
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Credits for the photographs, with the statements their sources ask for.
private struct CreditsView: View {
    @State private var search = ""

    private struct Credit: Identifiable {
        var id: String
        var name: String
        var detail: String
        var page: URL
    }

    private static let credits: [Credit] = DishCatalog.shared.dishes.compactMap { dish in
        dish.image.map { Credit(id: dish.id, name: MenuText.display(dish.names[0].capitalizedFirst), detail: [$0.author, $0.license].compactMap { $0 }.joined(separator: " · "), page: $0.page) }
    }.sorted { $0.name < $1.name }

    var body: some View {
        let shown = search.isEmpty ? Self.credits : Self.credits.filter { TextNormalizer.fold($0.name + " " + $0.detail).contains(TextNormalizer.fold(search)) }
        List {
            if search.isEmpty {
                Section {
                    Text("Photos come from Wikimedia Commons and from works found through Openverse, under the licenses shown with each picture. They may be cropped to fit.")
                    Text("This app uses the Openverse API but is not endorsed or certified by Openverse. It is not affiliated with the Wikimedia Foundation.")
                }
                .font(.footnote)
            }
            Section {
                ForEach(shown) { credit in
                    Link(destination: credit.page) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: credit.name).foregroundStyle(.primary)
                            Text(verbatim: credit.detail).font(.footnote).foregroundStyle(.quiet)
                        }
                    }
                }
            }
        }
        .searchable(text: $search)
        .navigationTitle("Photo Credits")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
