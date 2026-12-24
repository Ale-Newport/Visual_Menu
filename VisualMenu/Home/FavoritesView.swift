import MenuCore
import SwiftData
import SwiftUI

/// Favourite dishes from every menu.
struct FavoritesView: View {
    @Query(filter: #Predicate<DishRecord> { $0.favoritedAt != nil }, sort: \DishRecord.favoritedAt, order: .reverse) private var dishes: [DishRecord]
    @Namespace private var zoom
    @State private var selection: DishRecord?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(dishes) { dish in
                    Button { selection = dish } label: { DishRow(dish: dish, caption: dish.menu?.displayTitle) }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: dish.id, in: zoom)
                    Divider().padding(.leading, 116)
                }
            }
            .frame(maxWidth: Metrics.readingWidth)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if dishes.isEmpty {
                ContentUnavailableView("No favorites yet", systemImage: "heart", description: Text("Tap the heart on a dish to keep it here."))
            }
        }
        .background(.paper)
        .navigationTitle("Favorites")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selection) { dish in
            DishDetailView(dish: dish).navigationTransition(.zoom(sourceID: dish.id, in: zoom))
        }
    }
}
