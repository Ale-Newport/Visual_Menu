import MenuCore
import SwiftUI
import Translation

/// Translates the restaurant's descriptions on device. Dish names stay as printed.
@Observable
final class MenuTranslation {
    var configuration: TranslationSession.Configuration?
    var hasFailed = false

    func isUseful(for menu: MenuRecord) -> Bool {
        guard let source = menu.languageCode, source != DishPhotos.language else { return false }
        return menu.dishes.contains { $0.details != nil && $0.translationLanguage != DishPhotos.language }
    }

    func begin(_ menu: MenuRecord) {
        guard let source = menu.languageCode else { return }
        let next = TranslationSession.Configuration(source: .init(identifier: source), target: .init(identifier: DishPhotos.language))
        if configuration == next { configuration?.invalidate() } else { configuration = next }
    }

    func run(_ session: sending TranslationSession, on dishes: [DishRecord]) async {
        let pending = dishes.filter { $0.details != nil && $0.translationLanguage != DishPhotos.language }
        let sources = Dictionary(pending.map { ($0.id.uuidString, $0.details ?? "") }, uniquingKeysWith: { first, _ in first })
        guard !sources.isEmpty else { return }
        do {
            let texts = try await Self.translate(sources, with: session)
            for dish in pending where !dish.isDeleted {
                guard let text = texts[dish.id.uuidString] else { continue }
                dish.translatedDetails = text
                dish.translationLanguage = DishPhotos.language
            }
            try? dishes.first?.modelContext?.save()
        } catch is CancellationError {
        } catch {
            hasFailed = true
        }
    }

    @concurrent
    private static func translate(_ sources: [String: String], with session: sending TranslationSession) async throws -> [String: String] {
        let answers = try await session.translations(from: sources.map { TranslationSession.Request(sourceText: $0.value, clientIdentifier: $0.key) })
        return Dictionary(answers.compactMap { answer in answer.clientIdentifier.map { ($0, answer.targetText) } }, uniquingKeysWith: { first, _ in first })
    }
}

extension View {
    func menuTranslation(_ translation: MenuTranslation, menu: MenuRecord) -> some View {
        modifier(TranslationModifier(translation: translation, dishes: { menu.dishes }))
    }

    func dishTranslation(_ translation: MenuTranslation, dish: DishRecord) -> some View {
        modifier(TranslationModifier(translation: translation, dishes: { [dish] }))
    }
}

private struct TranslationModifier: ViewModifier {
    @Bindable var translation: MenuTranslation
    let dishes: () -> [DishRecord]

    func body(content: Content) -> some View {
        content
            .translationTask(translation.configuration) { session in
                await translation.run(session, on: dishes())
            }
            .alert("Translation isn’t available", isPresented: $translation.hasFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The language may need to be downloaded first. Check your connection and try again.")
            }
    }
}
