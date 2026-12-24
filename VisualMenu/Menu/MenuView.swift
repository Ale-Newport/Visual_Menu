import MenuCore
import SwiftData
import SwiftUI
import Translation

/// The visual menu: every dish as a photograph, in the restaurant's own order.
struct MenuView: View {
    let menu: MenuRecord

    enum Sheet: Identifiable {
        case review, info, pages
        case edit(DishRecord), photo(DishRecord), compare(DishRecord)
        case add

        var id: String {
            switch self {
            case .review: "review"
            case .info: "info"
            case .pages: "pages"
            case .add: "add"
            case .edit(let dish): "edit-\(dish.id)"
            case .photo(let dish): "photo-\(dish.id)"
            case .compare(let dish): "compare-\(dish.id)"
            }
        }
    }

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Namespace private var zoom
    @State private var browser = MenuBrowser()
    @State private var capture = CaptureFlow()
    @State private var selection: DishRecord?
    @State private var sheet: Sheet?
    @State private var isChoosing = false
    @State private var isConfirmingDeletion = false
    @State private var visibleSection: UUID?
    @State private var position = ScrollPosition(idType: UUID.self)
    @State private var translation = MenuTranslation()

    var body: some View {
        let groups = browser.groups(of: menu)
        ScrollView {
            MenuContent(groups: groups, browser: browser, usesList: services.settings.usesListLayout, zoom: zoom, open: { selection = $0 }, present: { sheet = $0 }) {
                MenuHeader(menu: menu, isNarrowed: browser.isNarrowed) { sheet = .review }
            }
        }
        .scrollPosition($position, anchor: .top)
        .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.4) { visible in
            let shown = Set(visible)
            if let current = groups.first(where: { shown.contains($0.id) || $0.dishes.contains { shown.contains($0.id) } }) { visibleSection = current.id }
        }
        .overlay { if groups.isEmpty { NoDishesView(browser: browser, isMenuEmpty: menu.dishes.isEmpty) } }
        .background(.paper)
        .safeAreaBar(edge: .top) {
            if groups.count > 1 {
                CategoryBar(groups: groups, current: visibleSection ?? groups.first?.id) { id in
                    withAnimation(.snappy) { position.scrollTo(id: id, anchor: .top) }
                    visibleSection = id
                }
            }
        }
        .navigationTitle(menu.displayTitle)
        .navigationSubtitle(Text("\(menu.dishes.count) dishes"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $browser.search, prompt: "Search dishes")
        .toolbar { toolbar }
        .navigationDestination(item: $selection) { dish in
            DishDetailView(dish: dish).navigationTransition(.zoom(sourceID: dish.id, in: zoom))
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .review: ReviewView(menu: menu)
            case .info: MenuInfoView(menu: menu)
            case .pages: PagesView(menu: menu, capture: capture)
            case .edit(let dish): DishEditor(menu: menu, dish: dish)
            case .add: DishEditor(menu: menu, dish: nil)
            case .photo(let dish): ChangePhotoView(dish: dish)
            case .compare(let dish): CompareView(menu: menu, first: dish)
            }
        }
        .fullScreenCover(isPresented: $isChoosing) { ChooseView(menu: menu) }
        .captureFlow(capture) { _ in }
        .menuTranslation(translation, menu: menu)
        .confirmationDialog("Delete this menu?", isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
            Button("Delete Menu", role: .destructive) {
                dismiss()
                try? services.library.delete(menu)
            }
        } message: {
            Text("Its scanned pages, corrections and favorites will be removed from this device.")
        }
        .task {
            menu.openedAt = .now
            // Dishes on screen ask for their own photos first; the rest follow quietly.
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await services.photos.findRemaining(in: menu, retryingAfter: [.seconds(60), .seconds(180)])
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) { FilterMenu(browser: browser, marks: MenuBrowser.availableMarks(in: menu)) }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") {
                @Bindable var settings = services.settings
                Picker("Layout", selection: $settings.usesListLayout) {
                    Label("Photos", systemImage: "square.grid.2x2").tag(false)
                    Label("List", systemImage: "list.bullet").tag(true)
                }
                .pickerStyle(.inline)
                Section {
                    if translation.isUseful(for: menu) {
                        Button("Translate Descriptions", systemImage: "translate") { translation.begin(menu) }
                    }
                    ShareMenuButton(menu: menu)
                }
                Section {
                    Button("Add Dish", systemImage: "plus") { sheet = .add }
                    if !menu.pages.isEmpty {
                        Button("Pages", systemImage: "doc.on.doc") { sheet = .pages }
                    }
                    Button("Menu Details", systemImage: "info.circle") { sheet = .info }
                }
                Section {
                    Button("Delete Menu", systemImage: "trash", role: .destructive) { isConfirmingDeletion = true }
                }
            }
            .accessibilityIdentifier("more")
        }
        if !menu.dishes.isEmpty {
            ToolbarItem(placement: .bottomBar) {
                // Text only: next to the search field the system would reduce a label to its icon.
                Button("Choose") { isChoosing = true }
                    .accessibilityHint("Shows dishes one at a time, for deciding at the table")
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
        }
        DefaultToolbarItem(kind: .search, placement: .bottomBar)
    }
}

/// Lazy grid or list of dishes under their headings.
private struct MenuContent<Header: View>: View {
    let groups: [MenuBrowser.Group]
    let browser: MenuBrowser
    let usesList: Bool
    let zoom: Namespace.ID
    let open: (DishRecord) -> Void
    let present: (MenuView.Sheet) -> Void
    @ViewBuilder let header: Header

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            LazyVGrid(columns: columns, alignment: .leading, spacing: usesList ? 0 : 22) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.dishes) { dish in
                            cell(dish)
                                .matchedTransitionSource(id: dish.id, in: zoom)
                                .contextMenu { DishActions(dish: dish, present: present) }
                        }
                    } header: {
                        SectionHeading(section: group.section, order: browser.order)
                            .padding(.horizontal, usesList ? Metrics.gutter : 0)
                            .id(group.id)
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, usesList ? 0 : Metrics.gutter)
        }
        .frame(maxWidth: usesList ? Metrics.readingWidth : .infinity)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
    }

    @ViewBuilder private func cell(_ dish: DishRecord) -> some View {
        if usesList {
            Button { open(dish) } label: { DishRow(dish: dish) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(dish.accessibilitySummary)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("dish")
        } else {
            DishCardButton(dish: dish, open: open)
        }
    }

    private var columns: [GridItem] {
        if usesList { return [GridItem(.flexible())] }
        // Two columns on every iPhone, one when text is very large, more on wider windows.
        return [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 300 : 158, maximum: 340), spacing: 14, alignment: .top)]
    }
}

private struct SectionHeading: View {
    let section: SectionInfo?
    let order: MenuBrowser.Order

    var body: some View {
        if let title = section?.title {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: MenuText.display(title))
                    .font(.menu(.title2, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                if let note = section?.note {
                    Text(verbatim: note).font(.menu(.subheadline)).foregroundStyle(.quiet)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
        } else {
            Color.clear.frame(height: 1)
        }
    }
}

private struct MenuHeader: View {
    let menu: MenuRecord
    let isNarrowed: Bool
    let review: () -> Void

    var body: some View {
        let count = menu.dishes.count { $0.needsReview }
        if count > 0, !isNarrowed {
            Button(action: review) {
                HStack(spacing: 12) {
                    Image(systemName: "eye.trianglebadge.exclamationmark").font(.title3).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Check \(count) dishes").font(.subheadline.weight(.semibold))
                        Text("Some text was hard to read.").font(.footnote).foregroundStyle(.quiet)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(.card, in: .rect(cornerRadius: 14))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Metrics.gutter)
            .padding(.vertical, 8)
            .accessibilityIdentifier("review")
        }
    }
}

/// Chips that jump between sections and follow the scroll position.
private struct CategoryBar: View {
    let groups: [MenuBrowser.Group]
    let current: UUID?
    let jump: (UUID) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(groups) { group in
                        let isCurrent = group.id == current
                        Button { jump(group.id) } label: {
                            Group {
                                if let title = group.section?.title { Text(verbatim: MenuText.display(title)) } else { Text("Other dishes") }
                            }
                            .font(.menu(.subheadline, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.card), in: .capsule)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        .id(group.id)
                    }
                }
                .padding(.horizontal, Metrics.gutter)
            }
            .scrollIndicators(.hidden)
            .onChange(of: current) { withAnimation(.snappy) { proxy.scrollTo(current, anchor: .center) } }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

private struct FilterMenu: View {
    @Bindable var browser: MenuBrowser
    let marks: [DietaryMark]

    var body: some View {
        Menu {
            Picker("Order", selection: $browser.order) {
                Text("Menu Order").tag(MenuBrowser.Order.menu)
                Text("Price: Low to High").tag(MenuBrowser.Order.priceUp)
                Text("Price: High to Low").tag(MenuBrowser.Order.priceDown)
            }
            Section {
                Toggle("Favorites", systemImage: "heart", isOn: $browser.showsFavoritesOnly)
            }
            if !marks.isEmpty {
                Section("Marked on the menu as") {
                    ForEach(marks, id: \.self) { mark in
                        Toggle(isOn: Binding { browser.marks.contains(mark) } set: { if $0 { browser.marks.insert(mark) } else { browser.marks.remove(mark) } }) {
                            Label { Text(mark.title) } icon: { Image(systemName: mark.symbol) }
                        }
                    }
                }
            }
            if browser.isFiltering {
                Button("Clear Filters", systemImage: "xmark.circle") { browser.clear() }
            }
        } label: {
            Label("Sort and Filter", systemImage: browser.isFiltering || browser.order != .menu ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
        }
        .accessibilityIdentifier("filter")
    }
}

private struct NoDishesView: View {
    let browser: MenuBrowser
    let isMenuEmpty: Bool

    var body: some View {
        if isMenuEmpty {
            ContentUnavailableView("This menu is empty", systemImage: "menucard", description: Text("Add dishes from the More menu."))
        } else if browser.isFiltering {
            ContentUnavailableView {
                Label("No matching dishes", systemImage: "line.3.horizontal.decrease")
            } description: {
                Text("Only marks printed on the menu count, so a dish may fit without saying so. Ask the staff.")
            } actions: {
                Button("Clear Filters") { browser.clear() }
            }
        } else {
            ContentUnavailableView.search(text: browser.search)
        }
    }
}

/// Long-press actions shared by the grid and the list.
struct DishActions: View {
    let dish: DishRecord
    let present: (MenuView.Sheet) -> Void

    @Environment(AppServices.self) private var services

    var body: some View {
        Button(dish.isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: dish.isFavorite ? "heart.slash" : "heart") {
            dish.isFavorite.toggle()
            try? dish.modelContext?.save()
        }
        Button("Compare", systemImage: "rectangle.split.2x1") { present(.compare(dish)) }
        Button("Edit", systemImage: "pencil") { present(.edit(dish)) }
        Button("Change Photo", systemImage: "photo.badge.arrow.down") { present(.photo(dish)) }
        Button("Delete Dish", systemImage: "trash", role: .destructive) { withAnimation { try? services.library.delete(dish) } }
    }
}
