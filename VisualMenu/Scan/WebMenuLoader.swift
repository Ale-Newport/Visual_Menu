import Foundation
import MenuCore
import WebKit

/// Opens a menu page off screen so it can be read like paper. Nothing of the site is shown or stored.
final class WebMenuLoader: NSObject, WKNavigationDelegate {
    struct Page {
        /// schema.org blocks, when the site publishes its menu as data.
        var jsonBlocks: [String]
        var rendering: Data
        var url: URL
        /// Links from the page that look like a menu file.
        var menuFiles: [URL]
    }

    private var continuation: CheckedContinuation<Void, any Error>?
    private var webView: WKWebView?

    func load(_ url: URL) async throws -> Page {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 430, height: 1600), configuration: configuration)
        webView.navigationDelegate = self
        self.webView = webView
        defer {
            webView.stopLoading()
            webView.navigationDelegate = nil
            self.webView = nil
        }

        let timeout = Task {
            try await Task.sleep(for: .seconds(25))
            self.finish(.failure(URLError(.timedOut)))
        }
        defer { timeout.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                webView.load(URLRequest(url: url))
            }
        } onCancel: {
            Task { @MainActor in self.finish(.failure(CancellationError())) }
        }
        try await settle(webView)

        let blocks = try? await webView.evaluateJavaScript("Array.from(document.querySelectorAll('script[type=\"application/ld+json\"]')).map(s => s.textContent)") as? [String]
        let links = try? await webView.evaluateJavaScript("Array.from(document.querySelectorAll('a[href]')).filter(a => /\\.pdf($|\\?)/i.test(a.href) || /\\b(menu|carta|speisekarte)\\b.*\\.(jpe?g|png)/i.test(a.href)).map(a => a.href)") as? [String]
        // Cookie bars and floating headers would otherwise be printed over the dishes.
        _ = try? await webView.evaluateJavaScript("document.querySelectorAll('body *').forEach(e => { const p = getComputedStyle(e).position; if (p === 'fixed' || p === 'sticky') e.style.setProperty('display', 'none', 'important') }); document.documentElement.style.overflow = 'visible'; document.body.style.overflow = 'visible'; true")
        let rendering = try await webView.pdf(configuration: WKPDFConfiguration())
        return Page(jsonBlocks: blocks ?? [], rendering: rendering, url: webView.url ?? url, menuFiles: (links ?? []).compactMap(MenuLink.url(from:)))
    }

    /// Waits until the page stops growing, so menus drawn by scripts are complete.
    private func settle(_ webView: WKWebView) async throws {
        var height = 0.0
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(350))
            let current = (try? await webView.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight); document.body.innerText.length + document.body.scrollHeight") as? Double) ?? 0
            if current > 0, current == height { return }
            height = current
        }
    }

    private func finish(_ result: Result<Void, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(.success(())) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { finish(.failure(error)) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { finish(.failure(error)) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(.failure(URLError(.badServerResponse))) }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Stay on web pages: no app links, no downloads, no leaving for the App Store.
        guard let scheme = action.request.url?.scheme?.lowercased() else { return .cancel }
        return ["https", "about", "data", "blob"].contains(scheme) ? .allow : .cancel
    }
}
