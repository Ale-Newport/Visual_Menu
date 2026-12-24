import MenuCore
import SwiftUI

/// Origin, licence and accuracy of a picture.
struct PhotoSourceView: View {
    let dish: DishRecord
    let changePhoto: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let image = dish.image {
                    let source = SourcePresentation(image)
                    Section {
                        Label { Text(source.title).font(.headline) } icon: { Image(systemName: source.symbol) }
                        Text(source.notice)
                    }
                    Section {
                        if image.source != .personal {
                            LabeledContent("Source") { Text(verbatim: image.provider) }
                        }
                        if image.source == .representative {
                            if let subject = image.subject { LabeledContent("Matched as") { Text(verbatim: MenuText.display(subject)) } }
                            LabeledContent("Match") { Text(Self.match(image.confidence)) }
                        }
                        if let author = image.author { LabeledContent("Author") { Text(verbatim: author) } }
                        if let license = image.license {
                            LabeledContent("License") {
                                if let url = image.licenseURL { Link(license, destination: url) } else { Text(verbatim: license) }
                            }
                        }
                        LabeledContent("Added") { Text(image.retrievedAt, format: .dateTime.day().month().year()) }
                        if let page = image.sourcePage { Link("View Original", destination: page) }
                    } footer: {
                        if image.source == .representative { Text("The picture may be cropped to fit.") }
                    }
                    Section { Button("Change Photo", action: changePhoto) }
                }
            }
            .navigationTitle("Picture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() }.tint(.action) } }
        }
        .presentationDetents([.medium, .large])
    }

    static func match(_ confidence: Double) -> LocalizedStringResource {
        switch confidence {
        case 0.9...: "Same dish"
        case 0.8...: "Same dish, sides may differ"
        default: "Similar dish"
        }
    }
}
