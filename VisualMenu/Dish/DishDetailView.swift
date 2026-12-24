import MenuCore
import SwiftUI

struct DishDetailView: View {
    let dish: DishRecord

    enum Sheet: Identifiable {
        case edit, photo, source, compare, scan
        var id: Self { self }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var sheet: Sheet?
    @State private var translation = MenuTranslation()

    private var isWide: Bool { horizontalSizeClass == .regular || verticalSizeClass == .compact }

    var body: some View {
        ScrollView {
            if isWide {
                HStack(alignment: .top, spacing: 32) {
                    DishHero(dish: dish) { sheet = .source }
                        .aspectRatio(1, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 24))
                        .frame(maxWidth: 460)
                    DishFacts(dish: dish, translation: translation).frame(maxWidth: Metrics.readingWidth)
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 0) {
                    DishHero(dish: dish) { sheet = .source }
                        .containerRelativeFrame(.vertical) { length, _ in min(max(300, length * 0.5), 460) }
                    DishFacts(dish: dish, translation: translation)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 20)
                }
            }
        }
        .ignoresSafeArea(edges: isWide ? [] : .top)
        .background(.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(dish.isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: dish.isFavorite ? "heart.fill" : "heart") {
                    dish.isFavorite.toggle()
                    try? dish.modelContext?.save()
                }
                .tint(dish.isFavorite ? .saffron : nil)
                .sensoryFeedback(.selection, trigger: dish.isFavorite)
                .accessibilityIdentifier("favorite")
                Menu("More", systemImage: "ellipsis") {
                    ShareDishButton(dish: dish)
                    Button("Compare", systemImage: "rectangle.split.2x1") { sheet = .compare }
                    if dish.facts.region != nil, dish.menu?.pages.isEmpty == false {
                        Button("See on Menu", systemImage: "doc.text.magnifyingglass") { sheet = .scan }
                    }
                    Section {
                        Button("Edit", systemImage: "pencil") { sheet = .edit }
                        Button("Change Photo", systemImage: "photo.badge.arrow.down") { sheet = .photo }
                    }
                }
                .accessibilityIdentifier("dishMore")
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .edit: if let menu = dish.menu { DishEditor(menu: menu, dish: dish) { dismiss() } }
            case .photo: ChangePhotoView(dish: dish)
            case .source: PhotoSourceView(dish: dish) { self.sheet = .photo }
            case .compare: if let menu = dish.menu { CompareView(menu: menu, first: dish) }
            case .scan: SeeOnMenuView(dish: dish)
            }
        }
        .dishTranslation(translation, dish: dish)
    }
}

/// The photo with its origin always in view.
private struct DishHero: View {
    let dish: DishRecord
    let showSource: () -> Void

    @Environment(AppServices.self) private var services

    var body: some View {
        DishPhotoView(dish: dish, pixels: 1200)
            .accessibilityHidden(true)
            .overlay(alignment: .bottomLeading) {
                Group {
                    if let image = dish.image {
                        Button(action: showSource) { SourceBadge(source: SourcePresentation(image)) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows where the picture comes from")
                            .accessibilityIdentifier("source")
                    } else {
                        MissingPhotoNote(dish: dish, status: services.photos.status[dish.id])
                    }
                }
                .frame(minHeight: 44)
                .padding(12)
            }
    }
}

private struct MissingPhotoNote: View {
    let dish: DishRecord
    let status: DishPhotos.Status?

    @Environment(AppServices.self) private var services

    var body: some View {
        switch status {
        case .searching:
            chip(Text("Looking for a photo"))
        case .failed:
            Button { Task { await services.photos.retry(dish) } } label: {
                chip(Label("Couldn’t load a photo. Try again", systemImage: "arrow.clockwise"))
            }
            .buttonStyle(.plain)
        case .unavailable:
            chip(Text("No reliable photo of this dish"))
        case nil:
            EmptyView()
        }
    }

    private func chip(_ content: some View) -> some View {
        content
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.62), in: .capsule)
    }
}

/// Everything known about the dish, separated by who says it.
private struct DishFacts: View {
    let dish: DishRecord
    let translation: MenuTranslation

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: dish.displayName)
                    .font(.menu(.title, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("dishName")
                if let price = dish.priceText {
                    Text(verbatim: price)
                        .font(.menu(.title3))
                        .monospacedDigit()
                        .foregroundStyle(.quiet)
                }
            }
            .textSelection(.enabled)

            MenuStatement(dish: dish, translation: translation)
            DishExplanationSection(dish: dish)
            if let image = dish.image {
                InfoSection(title: "About the picture") {
                    Text(SourcePresentation(image).notice)
                }
            }
            StaffNotice()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What the restaurant itself says.
private struct MenuStatement: View {
    let dish: DishRecord
    let translation: MenuTranslation

    var body: some View {
        let facts = dish.facts
        if dish.details != nil || !facts.dietaryMarks.isEmpty || !facts.allergens.isEmpty || !facts.unexplainedCodes.isEmpty {
            InfoSection(title: "On the menu") {
                if let details = dish.displayDetails {
                    Text(verbatim: details)
                        .font(.menu(.body))
                        .textSelection(.enabled)
                    if let translated = dish.translatedDetails, dish.translationLanguage == DishPhotos.language {
                        Text(verbatim: translated)
                            .foregroundStyle(.quiet)
                            .textSelection(.enabled)
                    } else if let language = dish.menu?.languageCode, language != DishPhotos.language {
                        Button("Translate", systemImage: "translate") { if let menu = dish.menu { translation.begin(menu) } }
                            .font(.subheadline)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                }
                if !facts.dietaryMarks.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(facts.dietaryMarks, id: \.self) { mark in
                            Label { Text(mark.title) } icon: { Image(systemName: mark.symbol) }
                                .font(.subheadline)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.tint.opacity(0.12), in: .capsule)
                        }
                    }
                    .padding(.top, 4)
                }
                if !facts.allergens.isEmpty {
                    Label {
                        Text("Contains \(facts.allergens.map { String(localized: $0.title).localizedLowercase }.formatted(.list(type: .and)))")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.subheadline)
                }
                if !facts.unexplainedCodes.isEmpty {
                    Text("Marked \(facts.unexplainedCodes.joined(separator: ", ")). The scanned pages don’t explain what that means.")
                        .font(.footnote)
                        .foregroundStyle(.quiet)
                }
            }
        }
    }
}

/// General knowledge, kept apart from the restaurant's own words.
private struct DishExplanationSection: View {
    let dish: DishRecord

    @Environment(AppServices.self) private var services
    @State private var isLoading = true

    var body: some View {
        let explanation = dish.explanations[DishPhotos.language]
        Group {
            if let explanation {
                InfoSection(title: explanation.origin == .glossary ? "Words on the menu" : "What it is") {
                    Text(verbatim: explanation.text).textSelection(.enabled)
                    let typical = Self.typical(explanation.typicalIngredients, besides: dish.details)
                    if !typical.isEmpty {
                        Text("Usually made with \(typical.formatted(.list(type: .and))). This kitchen may do it differently.")
                            .foregroundStyle(.quiet)
                    }
                    switch explanation.origin {
                    case .catalog(let article):
                        if let article {
                            Link(destination: article) { Label("Read more on Wikipedia", systemImage: "arrow.up.forward").frame(minHeight: 44).contentShape(.rect) }
                                .font(.subheadline)
                        }
                    case .glossary:
                        Text("Only what the words mean. The staff can tell you how it is made here.")
                            .font(.footnote)
                            .foregroundStyle(.quiet)
                    }
                }
            } else if isLoading {
                InfoSection(title: "What it is") {
                    Text(verbatim: "Placeholder text of about the usual length for one sentence.").redacted(reason: .placeholder)
                }
                .accessibilityHidden(true)
            }
        }
        .task(id: dish.name) {
            isLoading = true
            _ = await services.photos.explanation(for: dish)
            isLoading = false
        }
    }

    /// Leaves out what the menu already says.
    private static func typical(_ ingredients: [String], besides details: String?) -> [String] {
        let stated = Set(TextNormalizer.contentTokens(details ?? "").map(TextNormalizer.stem))
        return ingredients.filter { ingredient in
            let stems = TextNormalizer.contentTokens(ingredient).map(TextNormalizer.stem)
            return stems.isEmpty || !stems.allSatisfy(stated.contains)
        }
    }
}

struct StaffNotice: View {
    var body: some View {
        Label {
            Text("Allergies or a strict diet? Always check with the restaurant staff. This app can’t tell what is safe for you.")
        } icon: {
            Image(systemName: "person.wave.2")
        }
        .font(.footnote)
        .foregroundStyle(.quiet)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 14))
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for row in arrange(subviews, width: bounds.width) {
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y), proposal: ProposedViewSize(item.size))
            }
        }
    }

    private struct Row { var y: CGFloat, width: CGFloat = 0, height: CGFloat = 0, items: [(index: Int, x: CGFloat, size: CGSize)] = [] }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row(y: 0)]
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if rows[rows.count - 1].width + size.width > width, !rows[rows.count - 1].items.isEmpty {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            let x = rows[rows.count - 1].width
            rows[rows.count - 1].items.append((index, x, size))
            rows[rows.count - 1].width = x + size.width + spacing
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
