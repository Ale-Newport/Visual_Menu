import MenuCore
import SwiftUI

/// Two dishes side by side, for the last doubt before ordering.
struct CompareView: View {
    let menu: MenuRecord
    let first: DishRecord

    @Environment(\.dismiss) private var dismiss
    @State private var second: DishRecord?
    @State private var search = ""

    var body: some View {
        NavigationStack {
            Group {
                if let second { Comparison(first: first, second: second) } else { picker }
            }
            .background(.paper)
            .navigationTitle(second == nil ? "Compare With" : "Compare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                if second != nil {
                    ToolbarItem(placement: .primaryAction) { Button("Change", systemImage: "arrow.left.arrow.right") { withAnimation { second = nil } } }
                }
            }
        }
    }

    /// Dishes of the same section come first: those are the ones people hesitate between.
    private var picker: some View {
        let wanted = TextNormalizer.fold(search)
        let others = menu.dishes
            .filter { $0.id != first.id && !$0.isDeleted && (wanted.isEmpty || TextNormalizer.fold($0.name).contains(wanted)) }
            .sorted { ($0.sectionID == first.sectionID ? 0 : 1, $0.isFavorite ? 0 : 1, $0.order) < ($1.sectionID == first.sectionID ? 0 : 1, $1.isFavorite ? 0 : 1, $1.order) }
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(others) { dish in
                    Button { withAnimation { second = dish } } label: { DishRow(dish: dish) }
                        .buttonStyle(.plain)
                    Divider().padding(.leading, 116)
                }
            }
        }
        .searchable(text: $search, prompt: "Search dishes")
    }
}

private struct Comparison: View {
    let first: DishRecord
    let second: DishRecord

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 24)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        ScrollView {
            layout {
                ComparedDish(dish: first)
                ComparedDish(dish: second)
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ComparedDish: View {
    let dish: DishRecord

    @Environment(AppServices.self) private var services

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DishPhotoView(dish: dish, pixels: 900)
                .aspectRatio(0.86, contentMode: .fit)
                .overlay(alignment: .bottomLeading) {
                    if let image = dish.image { SourceBadge(source: SourcePresentation(image), isCompact: true).padding(8) }
                }
                .clipShape(.rect(cornerRadius: Metrics.corner))
                .overlay(alignment: .topTrailing) { FavoriteButton(dish: dish).padding(4) }
            Text(verbatim: dish.displayName).font(.menu(.title3, weight: .semibold))
            if let price = dish.priceText { Text(verbatim: price).font(.menu(.body)).monospacedDigit() }
            if let details = dish.displayDetails { Text(verbatim: details).font(.menu(.subheadline)).foregroundStyle(.quiet) }
            if let explanation = dish.explanations[DishPhotos.language] {
                Text(verbatim: explanation.text).font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { _ = await services.photos.explanation(for: dish) }
    }
}
