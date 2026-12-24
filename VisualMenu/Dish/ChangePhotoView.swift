import ImagePlayground
import MenuCore
import PhotosUI
import SwiftUI

/// Replaces an unsuitable picture with another licensed photo, one's own, or an illustration made on the device.
struct ChangePhotoView: View {
    let dish: DishRecord

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @State private var phase = Phase.searching
    @State private var search: String
    @State private var ownPhoto: PhotosPickerItem?
    @State private var isPickingPhoto = false
    @State private var isShowingPlayground = false
    @State private var isAskingConsent = false
    @State private var savingURL: URL?
    @State private var hasFailed = false
    @State private var term: String

    private enum Phase {
        case searching, failed
        case loaded([ImageCandidate])
    }

    init(dish: DishRecord) {
        self.dish = dish
        search = dish.displayName
        term = dish.displayName
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    sources
                    if services.settings.usesOnlinePhotos {
                        InfoSection(title: "Openly licensed photos") { results }
                    }
                }
                .padding(Metrics.gutter)
            }
            .background(.paper)
            .navigationTitle("Change Photo")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search for a dish")
            .onSubmit(of: .search) { term = search }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } } }
        }
        .task(id: term) { await load() }
        .photosPicker(isPresented: $isPickingPhoto, selection: $ownPhoto, matching: .images)
        .onChange(of: ownPhoto) { Task { await useOwnPhoto() } }
        .imagePlaygroundSheet(isPresented: $isShowingPlayground, concepts: [.extracted(from: concept, title: dish.displayName)]) { url in
            save(url, source: .generated, provider: "Image Playground")
        }
        .sheet(isPresented: $isAskingConsent) { GenerationConsentView { Task { await generate() } } }
        .alert("The picture couldn’t be used", isPresented: $hasFailed) { Button("OK", role: .cancel) {} } message: { Text("Check your connection or pick another one.") }
    }

    private var concept: String { [dish.displayName, dish.details].compactMap { $0 }.joined(separator: ". ") }

    @ViewBuilder private var sources: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isPickingPhoto = true } label: { SourceRow(title: "Use My Own Photo", symbol: "photo.on.rectangle") }
            if supportsImagePlayground {
                Divider().padding(.leading, 52)
                Button { isShowingPlayground = true } label: { SourceRow(title: "Create with Image Playground", symbol: "apple.image.playground") }
            }
            if services.settings.isGenerationConfigured {
                Divider().padding(.leading, 52)
                Button {
                    if services.settings.generationConsent == .granted { Task { await generate() } } else { isAskingConsent = true }
                } label: { SourceRow(title: "Generate an Illustration", symbol: "sparkles") }
            }
            if dish.image != nil {
                Divider().padding(.leading, 52)
                Button {
                    services.photos.removePicture(from: dish)
                    dismiss()
                } label: { SourceRow(title: "Show No Photo", symbol: "eye.slash") }
            }
        }
        .background(.card, in: .rect(cornerRadius: 14))
    }

    @ViewBuilder private var results: some View {
        switch phase {
        case .searching:
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
        case .failed:
            VStack(alignment: .leading, spacing: 10) {
                Text("Photos couldn’t be loaded.").foregroundStyle(.quiet)
                Button("Try Again") { Task { await load() } }
            }
        case .loaded(let candidates) where candidates.isEmpty:
            Text("Nothing found. Try a shorter or more general name.").foregroundStyle(.quiet)
        case .loaded(let candidates):
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 14) {
                ForEach(candidates, id: \.url) { candidate in
                    Button { Task { await use(candidate) } } label: { CandidateCell(candidate: candidate, isSaving: savingURL == candidate.url) }
                        .buttonStyle(.plain)
                        .disabled(savingURL != nil)
                }
            }
        }
    }

    private func load() async {
        guard services.settings.usesOnlinePhotos else { return }
        phase = .searching
        var query = await services.photos.query(for: dish)
        if term != dish.displayName {
            let match = DishIdentifier().match(name: term)
            query = DishImageQuery(name: term, languageCode: query.languageCode, cuisine: query.cuisine, match: match)
        }
        do {
            let found = try await services.photos.resolver.alternatives(for: query)
            guard !Task.isCancelled else { return }
            phase = .loaded(found)
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
    }

    private func use(_ candidate: ImageCandidate) async {
        savingURL = candidate.url
        defer { savingURL = nil }
        do {
            try await services.photos.use(candidate, for: dish)
            try? dish.modelContext?.save()
            dismiss()
        } catch {
            hasFailed = true
        }
    }

    private func useOwnPhoto() async {
        guard let ownPhoto else { return }
        self.ownPhoto = nil
        guard let data = try? await ownPhoto.loadTransferable(type: Data.self), let image = PageImage.decode(data, maxPixelSize: 1600) else {
            hasFailed = true
            return
        }
        store(image, source: .personal, provider: "")
    }

    private func save(_ url: URL, source: ImageSourceKind, provider: String) {
        guard let image = PageImage.decode(contentsOf: url, maxPixelSize: 1600) else {
            hasFailed = true
            return
        }
        store(image, source: source, provider: provider)
    }

    private func store(_ image: CGImage, source: ImageSourceKind, provider: String) {
        do {
            try services.photos.use(image, source: source, provider: provider, for: dish)
            try? dish.modelContext?.save()
            dismiss()
        } catch {
            hasFailed = true
        }
    }

    private func generate() async {
        do {
            try await services.photos.generate(for: dish)
            dismiss()
        } catch {
            hasFailed = true
        }
    }
}

private struct SourceRow: View {
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .labelReservedIconWidth(26)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .padding(.horizontal, 14)
            .contentShape(.rect)
    }
}

private struct CandidateCell: View {
    let candidate: ImageCandidate
    let isSaving: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Color.clear
                .aspectRatio(1.2, contentMode: .fit)
                .overlay {
                    AsyncImage(url: candidate.url) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        case .failure: Image(systemName: "photo").foregroundStyle(.quiet)
                        default: ProgressView()
                        }
                    }
                }
                .background(.fill.tertiary)
                .clipShape(.rect(cornerRadius: 12))
                .overlay { if isSaving { ProgressView().padding(12).background(.regularMaterial, in: .circle) } }
            Text(verbatim: MenuText.display(candidate.title)).font(.footnote.weight(.medium)).lineLimit(2)
            Text(verbatim: [candidate.author, candidate.license].compactMap { $0 }.joined(separator: " · ")).font(.caption2).foregroundStyle(.quiet).lineLimit(2)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
