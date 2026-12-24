import MenuCore
import SwiftUI

/// One dish at a time, big, for deciding at the table. Ends with a list to read out or show to the staff.
struct ChooseView: View {
    let menu: MenuRecord

    @Environment(\.dismiss) private var dismiss
    @State private var dishes: [DishRecord]
    @State private var current: UUID?
    @State private var isShowingPicks = false

    init(menu: MenuRecord) {
        self.menu = menu
        // Drinks are rarely chosen by looks.
        let sections = menu.sections
        let food = sections.filter { !$0.isBeverages }
        dishes = (food.isEmpty ? sections : food).flatMap { menu.dishes(in: $0) }
    }

    var body: some View {
        let picks = menu.dishes.count { $0.isFavorite }
        NavigationStack {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(dishes) { dish in
                        ChoiceCard(dish: dish)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $current)
            .background(.paper)
            .safeAreaBar(edge: .bottom) {
                HStack(spacing: 12) {
                    if let dish = dishes.first(where: { $0.id == current }) ?? dishes.first {
                        Button {
                            dish.isFavorite.toggle()
                            try? dish.modelContext?.save()
                            if dish.isFavorite { next(after: dish) }
                        } label: {
                            Label(dish.isFavorite ? "On Your List" : "I Want This", systemImage: dish.isFavorite ? "heart.fill" : "heart")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.action)
                        .sensoryFeedback(.selection, trigger: dish.isFavorite)
                    }
                    Button { isShowingPicks = true } label: { Text("Your List (\(picks))") }
                        .buttonStyle(.glass)
                        .disabled(picks == 0)
                }
                .controlSize(.large)
                .frame(maxWidth: 560)
                .padding()
            }
            .navigationTitle(progress)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
            .sheet(isPresented: $isShowingPicks) { PicksView(menu: menu) }
        }
        .onAppear { current = current ?? dishes.first?.id }
    }

    private var progress: Text {
        let index = dishes.firstIndex { $0.id == current } ?? 0
        return Text("\(index + 1) of \(dishes.count)")
    }

    private func next(after dish: DishRecord) {
        guard let index = dishes.firstIndex(where: { $0.id == dish.id }), index + 1 < dishes.count else { return isShowingPicks = true }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(.snappy) { current = dishes[index + 1].id }
        }
    }
}

private struct ChoiceCard: View {
    let dish: DishRecord

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let layout = verticalSizeClass == .compact ? AnyLayout(HStackLayout(alignment: .top, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        layout {
            DishPhotoView(dish: dish, pixels: 1200)
                .overlay(alignment: .bottomLeading) {
                    if let image = dish.image { SourceBadge(source: SourcePresentation(image)).padding(12) }
                }
                .clipShape(.rect(cornerRadius: 24))
                .frame(minHeight: 180)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: dish.displayName).font(.menu(.title, weight: .bold))
                        Spacer(minLength: 12)
                        if let price = dish.shortPriceText { Text(verbatim: price).font(.menu(.title3)).monospacedDigit() }
                    }
                    if let details = dish.displayDetails { Text(verbatim: details).font(.menu(.body)).foregroundStyle(.quiet) }
                    if let explanation = dish.explanations[DishPhotos.language] { Text(verbatim: explanation.text).padding(.top, 4) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: verticalSizeClass == .compact ? .infinity : 190)
        }
        .frame(maxWidth: 720)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .modifier(LoadsExplanation(dish: dish))
    }
}

private struct LoadsExplanation: ViewModifier {
    let dish: DishRecord
    @Environment(AppServices.self) private var services

    func body(content: Content) -> some View {
        content.task { _ = await services.photos.explanation(for: dish) }
    }
}

/// The chosen dishes with their original names, large enough to show across a table.
private struct PicksView: View {
    let menu: MenuRecord

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let picks = menu.sections.flatMap { menu.dishes(in: $0) }.filter(\.isFavorite)
        NavigationStack {
            List {
                Section {
                    ForEach(picks) { dish in
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: dish.displayName).font(.menu(.title2, weight: .semibold))
                            Spacer(minLength: 12)
                            if let price = dish.shortPriceText { Text(verbatim: price).font(.menu(.body)).monospacedDigit().foregroundStyle(.quiet) }
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    }
                    .onDelete { offsets in
                        for index in offsets { picks[index].isFavorite = false }
                        try? menu.modelContext?.save()
                    }
                } footer: {
                    Text("These are the names on the menu, so you can show this to the staff.")
                }
            }
            .overlay { if picks.isEmpty { ContentUnavailableView("Your list is empty", systemImage: "heart") } }
            .navigationTitle("Your List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() }.tint(.action) } }
        }
        .presentationDetents([.medium, .large])
    }
}
