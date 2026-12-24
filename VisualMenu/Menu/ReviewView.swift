import MenuCore
import SwiftUI

/// Walks through the few dishes the scan was unsure about, one at a time.
struct ReviewView: View {
    let menu: MenuRecord

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var queue: [DishRecord]
    @State private var index = 0

    init(menu: MenuRecord) {
        self.menu = menu
        queue = menu.sections.flatMap { menu.dishes(in: $0) }.filter(\.needsReview)
    }

    var body: some View {
        NavigationStack {
            Group {
                if index < queue.count {
                    ReviewCard(menu: menu, dish: queue[index], advance: advance)
                        .id(queue[index].id)
                        .transition(.push(from: .trailing))
                } else {
                    ContentUnavailableView("All checked", systemImage: "checkmark.circle", description: Text("You can still edit any dish later."))
                }
            }
            .navigationTitle(index < queue.count ? Text("\(index + 1) of \(queue.count)") : Text("Check Dishes"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
    }

    private func advance() {
        withAnimation(.snappy) { index += 1 }
        guard index >= queue.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            dismiss()
        }
    }
}

private struct ReviewCard: View {
    let menu: MenuRecord
    let dish: DishRecord
    let advance: () -> Void

    @Environment(AppServices.self) private var services
    @State private var draft: DishDraft

    init(menu: MenuRecord, dish: DishRecord, advance: @escaping () -> Void) {
        self.menu = menu
        self.dish = dish
        self.advance = advance
        draft = DishDraft(dish: dish, menu: menu)
    }

    var body: some View {
        let reasons = ReviewReason.allCases.filter(dish.facts.reviewReasons.contains)
        Form {
            Section {
                PageCrop(dish: dish)
            } footer: {
                Text(verbatim: reasons.map { String(localized: $0.title) }.joined(separator: ". ") + ".")
            }
            Section {
                TextField("Name", text: $draft.name, axis: .vertical).font(.menu(.body, weight: .semibold))
                TextField("Description", text: $draft.details, axis: .vertical).font(.menu(.body)).lineLimit(1...4)
                ForEach($draft.prices) { $line in
                    LabeledContent("Price") {
                        TextField("Not on the menu", text: $line.amount).keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    }
                }
            }
            Section {
                Button(dish.facts.reviewReasons.contains(.possibleDuplicate) ? "Remove Duplicate" : "Not a Dish, Remove", role: .destructive) {
                    try? services.library.delete(dish)
                    advance()
                }
            }
        }
        .safeAreaBar(edge: .bottom) {
            Button {
                let isChanged = draft != DishDraft(dish: dish, menu: menu)
                try? isChanged ? services.library.edit(dish, draft.edit) : services.library.confirm(dish)
                advance()
            } label: { Text(draft != DishDraft(dish: dish, menu: menu) ? "Save" : "Looks Right").frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent)
                .tint(.action)
                .controlSize(.large)
                .disabled(!draft.isValid)
                .padding()
        }
    }
}
