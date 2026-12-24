import SwiftUI

/// Asks before anything is sent to an image model, naming what is sent and what is not.
struct GenerationConsentView: View {
    var onAllow: () -> Void = {}

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("When no photo of a dish exists, an AI service can draw one.")
                        .font(.title3.weight(.semibold))
                    ConsentRow(symbol: "arrow.up.circle", title: "What is sent", text: "The dish’s name, its description and its cuisine, to our server and the image model it uses.")
                    ConsentRow(symbol: "hand.raised", title: "What stays here", text: "Your scans, prices, the restaurant’s name, your location and anything about you.")
                    ConsentRow(symbol: "sparkles", title: "How it looks", text: "Every generated picture is marked as AI. It shows the idea of the dish, not the real plate.")
                    Text("You can change this at any time in Settings.").font(.footnote).foregroundStyle(.quiet)
                }
                .padding(20)
            }
            .safeAreaBar(edge: .bottom) {
                VStack(spacing: 8) {
                    Button {
                        services.settings.generationConsent = .granted
                        dismiss()
                        onAllow()
                    } label: { Text("Allow AI Illustrations").frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent)
                        .tint(.action)
                    Button {
                        services.settings.generationConsent = .declined
                        dismiss()
                    } label: { Text("Don’t Allow").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                }
                .controlSize(.large)
                .padding()
            }
            .navigationTitle("AI Illustrations")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.large])
    }
}

private struct ConsentRow: View {
    let symbol: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.quiet)
            }
        }
    }
}
