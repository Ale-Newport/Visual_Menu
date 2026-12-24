import Foundation

/// What a pasted or scanned link points to.
public enum LinkedMenu: Sendable {
    case pdf(Data)
    case image(Data)
    /// An HTML page that needs a renderer before it can be read.
    case webPage(URL)
}

public enum MenuLink {
    /// Accepts what people paste or what a QR code holds. Only web addresses are followed.
    public static func url(from text: String) -> URL? {
        var candidate = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, !candidate.contains(where: \.isWhitespace) else { return nil }
        if candidate.lowercased().hasPrefix("http://") { candidate = "https://" + candidate.dropFirst(7) }
        if !candidate.contains("://") {
            // "mailto:", "WIFI:" and friends are not menus.
            guard !candidate.contains(":") || candidate.contains(/^[\w.-]+:\d+/) else { return nil }
            candidate = "https://" + candidate
        }
        guard let url = URL(string: candidate), url.scheme?.lowercased() == "https", let host = url.host(), host.contains("."), host.last != ".", url.user() == nil else { return nil }
        return url
    }

    /// Finds out whether the link is a file that can be read directly.
    public static func open(_ url: URL, client: any HTTPClient) async throws -> LinkedMenu {
        let request = URLRequest(url: url, timeoutInterval: 20)
        let (data, response) = try await client.data(for: request)
        switch response.mimeType?.lowercased() {
        case "application/pdf", "application/x-pdf": return .pdf(data)
        case let type? where type.hasPrefix("image/"): return .image(data)
        case "text/html", "application/xhtml+xml": return .webPage(response.url ?? url)
        default:
            if data.starts(with: Data("%PDF".utf8)) { return .pdf(data) }
            throw ImportError.unsupportedFile
        }
    }
}
