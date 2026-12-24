import MenuCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Ways to bring a menu in.
enum CaptureSource: Hashable {
    case camera, photos, file, link, code
}

/// Presents capture and import screens, then the scan they lead to.
@Observable
final class CaptureFlow {
    enum Stage {
        case camera, code
        case scan(ScanSession)
    }

    var stage: Stage?
    var isPickingPhotos = false
    var isPickingFile = false
    var isEnteringLink = false
    var isCameraMissing = false
    /// Set when the new pages belong to an existing menu.
    @ObservationIgnored var target: ScanSession.Target?

    func begin(_ source: CaptureSource, target: ScanSession.Target? = nil) {
        self.target = target
        switch source {
        case .camera:
            if VNDocumentCameraViewController.isSupported { stage = .camera } else { isCameraMissing = true }
        case .code:
            if DataScannerViewController.isSupported { stage = .code } else { isCameraMissing = true }
        case .photos: isPickingPhotos = true
        case .file: isPickingFile = true
        case .link: isEnteringLink = true
        }
    }

    func read(_ input: ScanInput, services: AppServices) {
        let session = ScanSession(input, services: services, target: target)
        stage = .scan(session)
        session.start()
    }
}

extension View {
    /// Attaches the screens of a capture flow. `onFinish` receives the saved menu.
    func captureFlow(_ flow: CaptureFlow, onFinish: @escaping (MenuRecord) -> Void) -> some View {
        modifier(CaptureFlowModifier(flow: flow, onFinish: onFinish))
    }
}

private struct CaptureFlowModifier: ViewModifier {
    @Bindable var flow: CaptureFlow
    let onFinish: (MenuRecord) -> Void

    @Environment(AppServices.self) private var services
    @State private var photos: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: Binding { flow.stage != nil } set: { if !$0 { flow.stage = nil } }) {
                StageView(flow: flow, onFinish: onFinish)
            }
            .photosPicker(isPresented: $flow.isPickingPhotos, selection: $photos, maxSelectionCount: 12, selectionBehavior: .ordered, matching: .images)
            .onChange(of: photos) {
                guard !photos.isEmpty else { return }
                flow.read(.photos(photos), services: services)
                photos = []
            }
            .fileImporter(isPresented: $flow.isPickingFile, allowedContentTypes: [.pdf, .image]) { result in
                if case .success(let url) = result { flow.read(.file(url), services: services) }
            }
            .sheet(isPresented: $flow.isEnteringLink) {
                LinkEntryView { flow.read(.link($0), services: services) }
            }
            .alert("The camera isn’t available", isPresented: $flow.isCameraMissing) {
                Button("Choose Photos") { flow.begin(.photos, target: flow.target) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This device can’t scan with a camera. You can still import photos, a PDF or a link.")
            }
    }
}

private struct StageView: View {
    let flow: CaptureFlow
    let onFinish: (MenuRecord) -> Void

    @Environment(AppServices.self) private var services

    var body: some View {
        switch flow.stage {
        case .camera:
            DocumentCamera { pages in
                if pages.isEmpty { flow.stage = nil } else { flow.read(.documents(pages), services: services) }
            }
            .ignoresSafeArea()
        case .code:
            CodeScannerScreen { url in flow.read(.link(url), services: services) }
        case .scan(let session):
            ScanProgressView(session: session) { menu in
                flow.stage = nil
                onFinish(menu)
            } scanAgain: {
                flow.stage = nil
                flow.begin(.camera, target: flow.target)
            }
        case nil:
            Color.clear
        }
    }
}

/// Apple's document camera: live edge detection, automatic or manual shutter, flash, crop, retake and several pages.
private struct DocumentCamera: UIViewControllerRepresentable {
    /// Receives JPEG pages, or nothing when the person cancels.
    let onFinish: ([Data]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([Data]) -> Void
        init(onFinish: @escaping ([Data]) -> Void) { self.onFinish = onFinish }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            // One page at a time in memory; the scan object keeps its own files.
            let pages = (0..<scan.pageCount).compactMap { index in autoreleasepool { scan.imageOfPage(at: index).jpegData(compressionQuality: 0.9) } }
            onFinish(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onFinish([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: any Error) { onFinish([]) }
    }
}

/// Finds the QR code on a table and offers to read the menu behind it.
private struct CodeScannerScreen: View {
    let onOpen: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var found: URL?
    @State private var hasUnusableCode = false

    var body: some View {
        NavigationStack {
            CodeScanner { payload in
                if let url = MenuLink.url(from: payload) {
                    found = url
                    hasUnusableCode = false
                } else if found == nil {
                    hasUnusableCode = true
                }
            }
            .ignoresSafeArea()
            .safeAreaInset(edge: .bottom) {
                Group {
                    if let found {
                        Button {
                            onOpen(found)
                        } label: {
                            VStack(spacing: 2) {
                                Text("Read This Menu").font(.headline)
                                Text(verbatim: found.host() ?? "").font(.footnote).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.action)
                        .controlSize(.large)
                    } else {
                        Text(hasUnusableCode ? "This code isn’t a web link." : "Point the camera at the QR code on your table.")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .glassEffect()
                    }
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
            }
            .sensoryFeedback(.success, trigger: found)
        }
    }
}

private struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced, isHighlightingEnabled: true)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        if !controller.isScanning { try? controller.startScanning() }
    }

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) { controller.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in items { if let payload = code.payloadStringValue { onCode(payload) } }
        }
    }
}

private struct LinkEntryView: View {
    let onOpen: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("restaurant.com/menu", text: $text)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($isFocused)
                        .onSubmit(open)
                        .accessibilityLabel("Menu link")
                    PasteButton(payloadType: String.self) { values in
                        if let first = values.first { text = first }
                    }
                } footer: {
                    Text("Opens the page once and reads it on your device. Web pages, PDFs and images work.")
                }
            }
            .navigationTitle("Menu Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Read Menu", action: open).disabled(MenuLink.url(from: text) == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear { isFocused = true }
    }

    private func open() {
        guard let url = MenuLink.url(from: text) else { return }
        dismiss()
        onOpen(url)
    }
}
