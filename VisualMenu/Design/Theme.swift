import SwiftUI

/// Visual rules of the app.
///
/// One idea runs through every screen: words printed by the restaurant are set in the serif New York,
/// words written by the app are set in San Francisco. People can tell who is speaking without reading a label.
extension Font {
    static func menu(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .serif, weight: weight)
    }
}

extension ShapeStyle where Self == Color {
    /// Fill of prominent buttons. Darker than the accent at night so that white labels stay legible.
    static var action: Color { Color(.action) }
    static var saffron: Color { Color(.saffron) }
    /// Supporting text. The system's secondary colour is too faint on the tinted background.
    static var quiet: Color { Color(.quiet) }
    static var paper: Color { Color(.paper) }
    static var card: Color { Color(.card) }
}

enum Metrics {
    static let corner: CGFloat = 18
    static let gutter: CGFloat = 16
    /// Keeps lines of text readable on wide screens.
    static let readingWidth: CGFloat = 680
}

/// Small capsule telling where a picture comes from.
struct SourceBadge: View {
    let source: SourcePresentation
    var isCompact = false

    var body: some View {
        Label {
            Text(isCompact ? source.shortTitle : source.title)
        } icon: {
            Image(systemName: source.symbol)
        }
        .labelIconToTitleSpacing(4)
        .font(isCompact ? .caption2.weight(.medium) : .footnote.weight(.medium))
        .lineLimit(1)
        .padding(.horizontal, isCompact ? 7 : 10)
        .padding(.vertical, isCompact ? 4 : 6)
        .foregroundStyle(.white)
        .background(.black.opacity(0.72), in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Section of related information on the detail screens.
struct InfoSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.quiet)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
