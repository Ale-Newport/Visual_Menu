import MenuCore
import SwiftUI

/// What is known about the menu, and how sure the app is.
struct MenuInfoView: View {
    let menu: MenuRecord

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(menu: MenuRecord) {
        self.menu = menu
        name = menu.name ?? ""
    }

    var body: some View {
        let versions = services.library.versions(of: menu)
        NavigationStack {
            Form {
                Section("Restaurant") {
                    TextField("Restaurant name", text: $name).accessibilityIdentifier("restaurantName")
                    if menu.customTitle == nil, menu.restaurantName != nil {
                        Text(menu.restaurantNameIsConfirmed ? "Stated by the restaurant’s website." : "Read from the page, not verified.")
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                    }
                }
                Section("Menu") {
                    if let code = menu.languageCode, let language = Locale.current.localizedString(forLanguageCode: code) {
                        LabeledContent("Language") { Text(verbatim: language.localizedCapitalized) }
                    }
                    if let currency = menu.currencyCode {
                        LabeledContent("Currency") { Text(verbatim: Locale.current.localizedString(forCurrencyCode: currency)?.localizedCapitalized ?? currency) }
                    }
                    if let cuisine = menu.context.dominantCuisine, let title = Cuisine.title(cuisine) {
                        LabeledContent("Cuisine, judging by the dishes") { Text(title) }
                    }
                    if let date = menu.dateText { LabeledContent("Printed date") { Text(verbatim: date) } }
                    LabeledContent("Scanned") { Text(menu.createdAt, format: .dateTime.day().month().year().hour().minute()) }
                    if let url = menu.sourceURL { Link("Open Website", destination: url) }
                }
                if !menu.footnotes.isEmpty {
                    Section("Printed notes") {
                        ForEach(menu.footnotes, id: \.self) { Text(verbatim: $0).font(.menu(.subheadline)) }
                    }
                }
                if versions.count > 1 {
                    Section {
                        ForEach(versions) { version in
                            HStack {
                                Text(version.createdAt, format: .dateTime.day().month().year())
                                Spacer()
                                if version.id == menu.id { Text("This one").foregroundStyle(.quiet) } else { Text("\(version.dishes.count) dishes").foregroundStyle(.quiet) }
                            }
                        }
                    } header: {
                        Text("Scans of this menu")
                    } footer: {
                        Text("Favorites, corrections and photos carry over between scans. Prices never do.")
                    }
                }
            }
            .navigationTitle("Menu Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark", action: finish).tint(.action) } }
        }
        .onDisappear(perform: store)
    }

    private func finish() {
        dismiss()
    }

    private func store() {
        if !menu.isDeleted, name.trimmingCharacters(in: .whitespacesAndNewlines) != menu.name ?? "" { try? services.library.rename(menu, to: name) }
    }
}

enum Cuisine {
    static func title(_ id: String) -> LocalizedStringResource? {
        switch id {
        case "canarian": "Canarian"
        case "spanish": "Spanish"
        case "catalan": "Catalan"
        case "italian": "Italian"
        case "french": "French"
        case "mexican": "Mexican"
        case "american": "American"
        case "british": "British"
        case "japanese": "Japanese"
        case "chinese": "Chinese"
        case "thai": "Thai"
        case "vietnamese": "Vietnamese"
        case "korean": "Korean"
        case "indian": "Indian"
        case "greek": "Greek"
        case "peruvian": "Peruvian"
        case "argentinian": "Argentinian"
        case "cuban": "Cuban"
        case "portuguese": "Portuguese"
        case "german": "German"
        case "austrian": "Austrian"
        case "levantine": "Middle Eastern"
        case "moroccan": "Moroccan"
        case "venezuelan": "Venezuelan"
        case "galician": "Galician"
        case "basque": "Basque"
        case "valencian": "Valencian"
        case "indonesian": "Indonesian"
        case "turkish": "Turkish"
        case "brazilian": "Brazilian"
        default: nil
        }
    }
}

/// Scanned pages: add, scan again, remove.
struct PagesView: View {
    let menu: MenuRecord
    let capture: CaptureFlow

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var pageToDelete: Int?

    var body: some View {
        let pages = menu.pages.map(\.index)
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                    ForEach(Array(pages.enumerated()), id: \.element) { position, page in
                        VStack(spacing: 8) {
                            PageThumbnail(url: services.library.files.url(menu: menu.id, page: page))
                            HStack {
                                Text("Page \(position + 1)").font(.subheadline.weight(.medium))
                                Spacer()
                                Menu("Page options", systemImage: "ellipsis.circle") {
                                    Button("Scan Again", systemImage: "camera") { start(.camera, .replace(menu, page: page)) }
                                    Button("Replace from Photos", systemImage: "photo") { start(.photos, .replace(menu, page: page)) }
                                    if pages.count > 1 { Button("Remove Page", systemImage: "trash", role: .destructive) { pageToDelete = page } }
                                }
                                .labelStyle(.iconOnly)
                            }
                        }
                    }
                }
                .padding(Metrics.gutter)
            }
            .background(.paper)
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu("Add Pages", systemImage: "plus") {
                        Button("Camera", systemImage: "camera") { start(.camera, .append(menu)) }
                        Button("Photos", systemImage: "photo.on.rectangle") { start(.photos, .append(menu)) }
                        Button("PDF or Image File", systemImage: "folder") { start(.file, .append(menu)) }
                    }
                }
            }
            .confirmationDialog("Remove this page?", isPresented: Binding { pageToDelete != nil } set: { if !$0 { pageToDelete = nil } }, titleVisibility: .visible, presenting: pageToDelete) { page in
                Button("Remove Page", role: .destructive) { remove(page) }
            } message: { _ in
                Text("Dishes that only appear on it go too, except the ones you edited.")
            }
        }
    }

    /// The capture screens belong to the menu below, so this sheet closes first.
    private func start(_ source: CaptureSource, _ target: ScanSession.Target) {
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            capture.begin(source, target: target)
        }
    }

    private func remove(_ page: Int) {
        let remaining = menu.pages.filter { $0.index != page }
        Task {
            let parsed = await services.scanner.structure(remaining)
            try? services.library.update(menu, with: parsed, pages: remaining)
            services.library.files.delete(menu: menu.id, page: page)
        }
    }
}

private struct PageThumbnail: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .aspectRatio(0.72, contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFit() } }
            .task(id: url) { image = await Self.load(url).map { UIImage(cgImage: $0) } }
            .accessibilityHidden(true)
    }

    @concurrent
    private static func load(_ url: URL) async -> CGImage? { PageImage.decode(contentsOf: url, maxPixelSize: 600) }
}
