import MenuCore
import SwiftUI

/// Fixes what the scan got wrong, with the original print in view.
struct DishEditor: View {
    let menu: MenuRecord
    /// `nil` when adding a dish.
    let dish: DishRecord?
    var onDelete: () -> Void = {}

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var draft: DishDraft
    @State private var isNamingSection = false
    @State private var newSection = ""
    @State private var isConfirmingDeletion = false
    @State private var hasFailed = false

    init(menu: MenuRecord, dish: DishRecord?, onDelete: @escaping () -> Void = {}) {
        self.menu = menu
        self.dish = dish
        self.onDelete = onDelete
        draft = DishDraft(dish: dish, menu: menu)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let dish, dish.facts.region != nil {
                    Section("On the page") { PageCrop(dish: dish) }
                }
                DishFields(draft: $draft)
                Section {
                    Picker("Section", selection: $draft.sectionID) {
                        ForEach(menu.sections) { section in
                            Group { if let title = section.title { Text(verbatim: MenuText.display(title)) } else { Text("Other dishes") } }.tag(section.id)
                        }
                        if menu.sections.isEmpty { Text("Other dishes").tag(draft.sectionID) }
                    }
                    Button("New Section", systemImage: "plus") { isNamingSection = true }
                }
                if dish != nil {
                    Section { Button("Delete Dish", role: .destructive) { isConfirmingDeletion = true } }
                }
            }
            .navigationTitle(dish == nil ? "Add Dish" : "Edit Dish")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", action: save).tint(.action).disabled(!draft.isValid).accessibilityIdentifier("save")
                }
            }
            .alert("New Section", isPresented: $isNamingSection) {
                TextField("Name", text: $newSection)
                Button("Cancel", role: .cancel) { newSection = "" }
                Button("Add") {
                    if !newSection.trimmingCharacters(in: .whitespaces).isEmpty, let section = try? services.library.addSection(named: newSection, to: menu) { draft.sectionID = section.id }
                    newSection = ""
                }
            }
            .confirmationDialog("Delete this dish?", isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
                Button("Delete Dish", role: .destructive) {
                    guard let dish else { return }
                    dismiss()
                    onDelete()
                    try? services.library.delete(dish)
                }
            }
            .alert("The changes couldn’t be saved", isPresented: $hasFailed) { Button("OK", role: .cancel) {} }
        }
        .interactiveDismissDisabled(draft != DishDraft(dish: dish, menu: menu))
    }

    private func save() {
        do {
            if let dish { try services.library.edit(dish, draft.edit) } else { _ = try services.library.addDish(to: menu, draft.edit) }
            dismiss()
        } catch {
            hasFailed = true
        }
    }
}

/// Text being edited. Prices stay text until saved so any keyboard and decimal separator works.
struct DishDraft: Equatable {
    struct PriceLine: Identifiable, Equatable {
        var id = UUID()
        var amount: String
        var label: String
        var original: Price?

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.amount == rhs.amount && lhs.label == rhs.label }
    }

    var name: String
    var details: String
    var prices: [PriceLine]
    var sectionID: UUID
    var currencyCode: String?
    var symbol: String?

    init(dish: DishRecord?, menu: MenuRecord) {
        name = dish?.name ?? ""
        details = dish?.details ?? ""
        let known = dish?.prices ?? []
        prices = known.map { PriceLine(amount: Self.text(for: $0.amount), label: $0.label ?? "", original: $0) }
        if prices.isEmpty { prices = [PriceLine(amount: "", label: "")] }
        sectionID = dish?.sectionID ?? menu.sections.last?.id ?? menu.id
        currencyCode = known.first?.currencyCode ?? menu.currencyCode
        symbol = known.first?.symbol ?? menu.dishes.lazy.compactMap { $0.prices.first?.symbol }.first
    }

    /// "9.50" rather than "9.5", but "12" stays "12".
    private static func text(for amount: Decimal) -> String {
        let isWhole = amount == Decimal(NSDecimalNumber(decimal: amount).intValue)
        return amount.formatted(.number.grouping(.never).precision(.fractionLength(isWhole ? 0 : 2)))
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && prices.allSatisfy { $0.amount.trimmingCharacters(in: .whitespaces).isEmpty || Self.amount(from: $0.amount) != nil }
    }

    var edit: MenuLibrary.DishEdit {
        let values = prices.compactMap { line -> Price? in
            guard let amount = Self.amount(from: line.amount) else { return nil }
            let label = line.label.trimmingCharacters(in: .whitespacesAndNewlines)
            return Price(amount: amount, currencyCode: line.original?.currencyCode ?? currencyCode, symbol: line.original?.symbol ?? (currencyCode == nil ? symbol : nil), label: label.isEmpty ? nil : label)
        }
        return MenuLibrary.DishEdit(name: name, details: details, prices: values, sectionID: sectionID)
    }

    /// Reads "9,50", "9.50" and "9" the same way in every region.
    static func amount(from text: String) -> Decimal? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.wholeMatch(of: /\d{1,6}(?:[.,]\d{1,2})?/) != nil else { return nil }
        return Decimal(string: text.replacing(",", with: "."), locale: Locale(identifier: "en_US_POSIX"))
    }
}

private struct DishFields: View {
    @Binding var draft: DishDraft

    var body: some View {
        Section {
            TextField("Name", text: $draft.name, axis: .vertical)
                .font(.menu(.body, weight: .semibold))
                .accessibilityIdentifier("name")
            TextField("Description", text: $draft.details, axis: .vertical)
                .font(.menu(.body))
                .lineLimit(1...6)
        }
        Section("Price") {
            ForEach($draft.prices) { $line in
                HStack {
                    TextField("Amount", text: $line.amount)
                        .keyboardType(.decimalPad)
                        .monospacedDigit()
                        .frame(maxWidth: 110)
                        .accessibilityIdentifier("price")
                    if let unit = draft.currencyCode.flatMap({ Locale.current.localizedCurrencySymbol(forCurrencyCode: $0) }) ?? draft.symbol {
                        Text(verbatim: unit).foregroundStyle(.quiet)
                    }
                    Divider()
                    TextField("Portion (optional)", text: $line.label)
                }
            }
            .onDelete { draft.prices.remove(atOffsets: $0) }
            Button("Add Price", systemImage: "plus") { draft.prices.append(.init(amount: "", label: "")) }
        }
    }
}

private extension Locale {
    func localizedCurrencySymbol(forCurrencyCode code: String) -> String? {
        let formatter = NumberFormatter()
        formatter.locale = self
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        return formatter.currencySymbol
    }
}

/// The strip of the scanned page a dish was read from.
struct PageCrop: View {
    let dish: DishRecord

    @Environment(AppServices.self) private var services
    @State private var crop: UIImage?
    @State private var isMissing = false

    var body: some View {
        Group {
            if let crop {
                Image(uiImage: crop)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 170)
                    .clipShape(.rect(cornerRadius: 8))
            } else if !isMissing {
                Color.clear.frame(height: 70)
            }
        }
        .accessibilityLabel("Photo of this dish on the scanned menu")
        .task(id: dish.id) {
            guard let region = dish.facts.region, let menu = dish.menu else {
                isMissing = true
                return
            }
            let image = await Self.load(services.library.files.url(menu: menu.id, page: region.page), rect: region.rect)
            crop = image.map { UIImage(cgImage: $0) }
            isMissing = image == nil
        }
    }

    @concurrent
    private static func load(_ url: URL, rect: CGRect) async -> CGImage? {
        guard let page = PageImage.decode(contentsOf: url, maxPixelSize: 8000) else { return nil }
        return PageImage.crop(page, to: rect, padding: 0.015)
    }
}

/// The whole scanned page with one dish marked.
struct SeeOnMenuView: View {
    let dish: DishRecord

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @State private var page: UIImage?
    @State private var isMissing = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView([.vertical]) {
                    if let page, let region = dish.facts.region {
                        Image(uiImage: page)
                            .resizable()
                            .scaledToFit()
                            .overlay {
                                GeometryReader { geometry in
                                    let rect = region.rect
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(.tint, lineWidth: 3)
                                        .background(.tint.opacity(0.12), in: .rect(cornerRadius: 6))
                                        .frame(width: rect.width * geometry.size.width + 14, height: rect.height * geometry.size.height + 10)
                                        .position(x: rect.midX * geometry.size.width, y: rect.midY * geometry.size.height)
                                        .id("dish")
                                }
                            }
                            .accessibilityLabel("Scanned page with this dish marked")
                            .onAppear { proxy.scrollTo("dish", anchor: .center) }
                    }
                }
                .overlay { if isMissing { ContentUnavailableView("This page is no longer stored", systemImage: "doc") } }
            }
            .navigationTitle(Text(verbatim: dish.displayName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() }.tint(.action) } }
        }
        .task {
            guard let region = dish.facts.region, let menu = dish.menu else { return isMissing = true }
            let url = services.library.files.url(menu: menu.id, page: region.page)
            page = await Self.load(url).map { UIImage(cgImage: $0) }
            isMissing = page == nil
        }
    }

    @concurrent
    private static func load(_ url: URL) async -> CGImage? { PageImage.decode(contentsOf: url, maxPixelSize: 3000) }
}
