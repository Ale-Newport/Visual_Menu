import MenuCore
import SwiftUI

/// Image-first card for the grid.
struct DishCard: View {
    let dish: DishRecord

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DishPhotoView(dish: dish)
                .aspectRatio(1.08, contentMode: .fit)
                .overlay(alignment: .bottomLeading) {
                    if let image = dish.image { SourceBadge(source: SourcePresentation(image), isCompact: true).padding(8) }
                }
                .clipShape(.rect(cornerRadius: Metrics.corner))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: dish.displayName)
                    .font(.menu(.headline, weight: .semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                if let price = dish.shortPriceText {
                    Text(verbatim: price)
                        .font(.menu(.subheadline))
                        .monospacedDigit()
                }
                if let details = dish.translatedDetails ?? dish.displayDetails {
                    Text(verbatim: details)
                        .font(dish.translatedDetails == nil ? .menu(.footnote) : .footnote)
                        .foregroundStyle(.quiet)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
            }
            .padding(.horizontal, 2)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(.rect)
    }
}

/// A card that opens its dish, with the heart as a separate control.
struct DishCardButton: View {
    let dish: DishRecord
    let open: (DishRecord) -> Void

    var body: some View {
        Button { open(dish) } label: { DishCard(dish: dish) }
            .buttonStyle(.plain)
            .accessibilityLabel(dish.accessibilitySummary)
            .accessibilityIdentifier("dish")
            .overlay(alignment: .topTrailing) { FavoriteButton(dish: dish).padding(4) }
    }
}

/// Compact row for the list layout and favourites.
struct DishRow: View {
    let dish: DishRecord
    var caption: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            DishPhotoView(dish: dish, pixels: 320)
                .frame(width: 86, height: 86)
                .clipShape(.rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: dish.displayName)
                        .font(.menu(.headline, weight: .semibold))
                    Spacer(minLength: 0)
                    if let price = dish.shortPriceText {
                        Text(verbatim: price).font(.menu(.subheadline)).monospacedDigit()
                    }
                }
                if let details = dish.translatedDetails ?? dish.displayDetails {
                    Text(verbatim: details)
                        .font(dish.translatedDetails == nil ? .menu(.subheadline) : .subheadline)
                        .foregroundStyle(.quiet)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                if let caption {
                    Text(verbatim: caption).font(.footnote).foregroundStyle(.quiet)
                } else if let image = dish.image {
                    Text(SourcePresentation(image).title).font(.caption).foregroundStyle(.quiet)
                }
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}

struct FavoriteButton: View {
    let dish: DishRecord

    var body: some View {
        Button {
            dish.isFavorite.toggle()
            try? dish.modelContext?.save()
        } label: {
            Image(systemName: dish.isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(dish.isFavorite ? AnyShapeStyle(.saffron) : AnyShapeStyle(.white))
                .frame(width: 32, height: 32)
                .background(.black.opacity(0.45), in: .circle)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: dish.isFavorite)
        .accessibilityLabel(dish.isFavorite ? "Remove from favorites" : "Add to favorites")
        .accessibilityValue(Text(verbatim: dish.displayName))
    }
}
