import MenuCore
import SwiftUI

/// Shows the page being read and the dishes appearing from it.
struct ScanProgressView: View {
    let session: ScanSession
    let onFinish: (MenuRecord) -> Void
    let scanAgain: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        NavigationStack {
            Group {
                switch session.phase {
                case .opening, .reading, .finished: reading
                case .empty(let link): EmptyScanView(link: link, open: session.open, scanAgain: scanAgain)
                case .failed(let failure): FailedScanView(failure: failure, retry: session.retry, scanAgain: scanAgain)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.paper)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        session.cancel()
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled()
        .sensoryFeedback(.success, trigger: isFinished)
        .task(id: isFinished) {
            guard case .finished(let menu, _) = session.phase else { return }
            // Long enough to see that the dishes were found, short enough not to be a wait.
            try? await Task.sleep(for: .milliseconds(450))
            onFinish(menu)
        }
        .onChange(of: session.dishes.count) { _, count in
            guard count > 0 else { return }
            AccessibilityNotification.Announcement(String(localized: "\(count) dishes found")).post()
        }
    }

    private var isFinished: Bool { if case .finished = session.phase { true } else { false } }

    private var reading: some View {
        let layout = verticalSizeClass == .compact ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 20))
        return layout {
            PagePreview(image: session.pageImage, lines: session.lines)
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    if isFinished {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                    } else {
                        ProgressView()
                    }
                    Text(title)
                        .contentTransition(.numericText())
                }
                .font(.headline)
                .accessibilityElement(children: .combine)
                FoundDishes(dishes: session.dishes)
            }
            .animation(.snappy, value: session.dishes)
        }
        .padding(Metrics.gutter)
    }

    private var title: LocalizedStringKey {
        if !session.dishes.isEmpty { return "\(session.dishes.count) dishes found" }
        if case .opening = session.phase { return "Opening menu" }
        return session.pageCount > 1 ? "Reading page \(session.pageNumber) of \(session.pageCount)" : "Reading menu"
    }
}

/// The page with every recognised line marked.
private struct PagePreview: View {
    let image: UIImage?
    let lines: [CGRect]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        Canvas { context, size in
                            for line in lines {
                                let rect = CGRect(x: line.minX * size.width, y: line.minY * size.height, width: line.width * size.width, height: line.height * size.height).insetBy(dx: -2, dy: -1)
                                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(.accentColor.opacity(0.22)))
                            }
                        }
                        .opacity(lines.isEmpty ? 0 : 1)
                        .animation(reduceMotion ? nil : .easeIn(duration: 0.3), value: lines.isEmpty)
                    }
                    .clipShape(.rect(cornerRadius: 10))
                    .shadow(color: .black.opacity(0.15), radius: 16, y: 6)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

/// The last few dishes found, newest at the bottom, like an order being written down.
private struct FoundDishes: View {
    let dishes: [ScanSession.FoundDish]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(dishes.suffix(4)) { dish in
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: dish.name).lineLimit(1)
                    Spacer(minLength: 12)
                    if let price = dish.price { Text(verbatim: price).monospacedDigit() }
                }
                .font(.menu(.body))
                .padding(.vertical, 9)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: 480, minHeight: 160, alignment: .top)
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct EmptyScanView: View {
    let link: URL?
    let open: (URL) -> Void
    let scanAgain: () -> Void

    var body: some View {
        if let link {
            ContentUnavailableView {
                Label("There’s a QR code here", systemImage: "qrcode")
            } description: {
                Text("The menu is probably at \(link.host() ?? "").")
            } actions: {
                Button("Read That Menu") { open(link) }.buttonStyle(.glassProminent)
.tint(.action)
                Button("Scan Again", action: scanAgain)
            }
        } else {
            ContentUnavailableView {
                Label("No dishes found", systemImage: "text.page.badge.magnifyingglass")
            } description: {
                Text("Try again with the whole page in view, flat, and without glare. Handwritten menus work best up close.")
            } actions: {
                Button("Scan Again", action: scanAgain).buttonStyle(.glassProminent)
.tint(.action)
            }
        }
    }
}

private struct FailedScanView: View {
    let failure: ScanFailure
    let retry: () -> Void
    let scanAgain: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            switch failure {
            case .offline, .unreachable, .unknown: Button("Try Again", action: retry).buttonStyle(.glassProminent)
.tint(.action)
            case .unsupportedFile, .protectedPDF: EmptyView()
            }
            Button("Scan with Camera", action: scanAgain)
        }
    }

    private var symbol: String {
        switch failure {
        case .offline: "wifi.slash"
        case .unreachable: "network.slash"
        case .protectedPDF: "lock.doc"
        case .unsupportedFile, .unknown: "doc.questionmark"
        }
    }

    private var title: LocalizedStringKey {
        switch failure {
        case .offline: "You’re offline"
        case .unreachable: "The page didn’t open"
        case .protectedPDF: "This PDF is locked"
        case .unsupportedFile: "This file can’t be read"
        case .unknown: "The menu couldn’t be read"
        }
    }

    private var message: LocalizedStringKey {
        switch failure {
        case .offline: "Links need a connection. Scanning paper menus works without one."
        case .unreachable: "The site may be down, or it may not allow secure connections."
        case .protectedPDF: "It needs a password. Take a screenshot of the menu and import that instead."
        case .unsupportedFile: "Use a photo, a screenshot or a PDF."
        case .unknown: "Something went wrong while reading it. Nothing was saved."
        }
    }
}
