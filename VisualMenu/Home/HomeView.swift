import MenuCore
import SwiftData
import SwiftUI

struct HomeView: View {
    let capture: CaptureFlow

    @Environment(AppServices.self) private var services
    @Query(sort: \MenuRecord.openedAt, order: .reverse) private var menus: [MenuRecord]
    @State private var isShowingSettings = false

    var body: some View {
        ScrollView {
            if menus.isEmpty {
                WelcomeView { capture.read(.sample, services: services) }
            } else {
                RecentMenus(menus: menus)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.paper)
        .navigationTitle("Visual Menu")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !menus.isEmpty {
                    NavigationLink(value: HomeDestination.favorites) { Label("Favorites", systemImage: "heart") }
                }
                Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
            }
        }
        .safeAreaBar(edge: .bottom) { CaptureBar(capture: capture) }
        .sheet(isPresented: $isShowingSettings) { SettingsView() }
    }
}

/// The two things people come here for, within reach of a thumb.
private struct CaptureBar: View {
    let capture: CaptureFlow

    var body: some View {
        HStack(spacing: 12) {
            Button {
                capture.begin(.camera)
            } label: {
                Label("Scan Menu", systemImage: "text.viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glassProminent)
            .tint(.action)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("scan")

            Menu {
                Button("Photos", systemImage: "photo.on.rectangle") { capture.begin(.photos) }
                Button("PDF or Image File", systemImage: "folder") { capture.begin(.file) }
                Button("Web Link", systemImage: "link") { capture.begin(.link) }
                Button("QR Code", systemImage: "qrcode.viewfinder") { capture.begin(.code) }
            } label: {
                Label("Import Menu", systemImage: "square.and.arrow.down")
                    .labelStyle(.iconOnly)
                    .font(.headline)
                    .frame(minWidth: 32, minHeight: 32)
            }
            .buttonStyle(.glass)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("import")
        }
        .controlSize(.large)
        // Larger than this the button would cover the screen; holding it shows the label enlarged instead.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: 520)
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 10)
    }
}

/// First launch: the idea of the app in one picture, and a real menu to try it on.
private struct WelcomeView: View {
    let trySample: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text("Scan a menu and see what every dish looks like.")
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            MenuComesAlive()
            Button("Try It with a Sample Menu", systemImage: "menucard", action: trySample)
                .font(.body.weight(.medium))
                .accessibilityIdentifier("sample")
        }
        .frame(maxWidth: 520, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }
}

/// A printed menu whose lines have turned into plates.
private struct MenuComesAlive: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var isAlive = false

    private struct Line: Identifiable {
        var id: String { photo }
        var photo: String, name: String, details: String, price: String
    }

    private let lines = [
        Line(photo: "HeroBurrata", name: "Burrata", details: "tomate, albahaca", price: "12"),
        Line(photo: "HeroRatatouille", name: "Ratatouille", details: "calabacín, tomate", price: "14"),
        Line(photo: "HeroProfiteroles", name: "Profiteroles", details: "chocolate caliente", price: "7"),
    ]

    var body: some View {
        VStack(spacing: 18) {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                HStack(spacing: 16) {
                    Image(line.photo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 92)
                        .clipShape(.rect(cornerRadius: 14))
                        .scaleEffect(isAlive ? 1 : 0.6)
                        .opacity(isAlive ? 1 : 0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.25).delay(0.25 + Double(index) * 0.18), value: isAlive)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: line.name).font(.menu(.title3, weight: .semibold))
                        Text(verbatim: line.details).font(.menu(.subheadline)).foregroundStyle(.quiet)
                    }
                    Spacer(minLength: 0)
                    Text(verbatim: line.price).font(.menu(.title3)).monospacedDigit()
                }
            }
        }
        .padding(18)
        .background(.card, in: .rect(cornerRadius: 24))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example of a menu where every dish has a photo")
        .onAppear { isAlive = true }
    }
}

private struct RecentMenus: View {
    let menus: [MenuRecord]

    @Environment(AppServices.self) private var services
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var menuToDelete: MenuRecord?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 300 : 300), spacing: Metrics.gutter)], spacing: Metrics.gutter) {
            ForEach(menus) { menu in
                NavigationLink(value: menu) { MenuCard(menu: menu) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Delete Menu", systemImage: "trash", role: .destructive) { menuToDelete = menu }
                    }
                    .accessibilityAction(named: "Delete Menu") { menuToDelete = menu }
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 8)
        .confirmationDialog("Delete this menu?", isPresented: Binding { menuToDelete != nil } set: { if !$0 { menuToDelete = nil } }, titleVisibility: .visible, presenting: menuToDelete) { menu in
            Button("Delete Menu", role: .destructive) { withAnimation { try? services.library.delete(menu) } }
        } message: { _ in
            Text("Its scanned pages, corrections and favorites will be removed from this device.")
        }
    }
}

/// A menu remembered by what it looks like: its dishes.
private struct MenuCard: View {
    let menu: MenuRecord

    var body: some View {
        let dishes = menu.dishes
        VStack(alignment: .leading, spacing: 0) {
            PhotoStrip(dishes: Self.cover(dishes))
                .frame(height: 148)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: menu.displayTitle)
                    .font(.menu(.title3, weight: .semibold))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text("\(dishes.count) dishes")
                    Text(verbatim: "·").accessibilityHidden(true)
                    Text(menu.createdAt, format: .dateTime.day().month(.abbreviated))
                    if menu.origin == .sample {
                        Text(verbatim: "·").accessibilityHidden(true)
                        Text("Sample")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.quiet)
            }
            .padding(14)
        }
        .background(.card)
        .clipShape(.rect(cornerRadius: Metrics.corner))
        .contentShape(.rect(cornerRadius: Metrics.corner))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Metrics.corner))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("menuCard")
    }

    /// Favourites first, then dishes with real pictures.
    private static func cover(_ dishes: [DishRecord]) -> [DishRecord] {
        Array(dishes.sorted { lhs, rhs in
            let left = (lhs.isFavorite ? 2 : 0) + (lhs.image != nil ? 1 : 0), right = (rhs.isFavorite ? 2 : 0) + (rhs.image != nil ? 1 : 0)
            return left == right ? lhs.order < rhs.order : left > right
        }.prefix(3))
    }
}

/// One large photo and two small ones.
private struct PhotoStrip: View {
    let dishes: [DishRecord]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                if let first = dishes.first {
                    DishPhotoView(dish: first)
                        .frame(width: dishes.count > 1 ? proxy.size.width * 0.62 : proxy.size.width)
                }
                if dishes.count > 1 {
                    VStack(spacing: 2) {
                        ForEach(dishes.dropFirst()) { DishPhotoView(dish: $0, pixels: 420) }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
