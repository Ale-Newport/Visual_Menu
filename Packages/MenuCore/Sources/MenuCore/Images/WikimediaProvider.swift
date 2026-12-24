import Foundation
import NaturalLanguage

/// Finds the lead photograph of the encyclopaedia article about a dish, then its licence on Commons.
///
/// Titles and redirects are resolved directly, which is precise and keeps working when full-text search is overloaded.
public struct WikimediaProvider: DishImageProvider {
    public let name = "Wikimedia Commons"
    private let client: any HTTPClient

    public init(client: any HTTPClient) {
        self.client = client
    }

    public func candidates(for query: DishImageQuery) async throws -> [ImageCandidate] {
        var languages: [String] = []
        // "Saltimbocca alla romana" on a Spanish menu is best known to the Italian encyclopaedia.
        for language in [query.languageCode, Self.language(of: query.name), "es", "en"].compactMap({ $0 }) where !languages.contains(language) && Self.supportedLanguages.contains(language) {
            languages.append(language)
        }
        func isRelevant(_ article: Article) -> Bool { CandidateScorer.score(article.placeholder, for: query) >= CandidateScorer.minimumScore }
        var articles: [Article] = []
        var failure: (any Error)?
        for language in languages {
            do {
                articles += try await lookUp(titles: Self.titles(for: query), language: language)
                if articles.contains(where: isRelevant) { break }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = error
            }
        }
        if !articles.contains(where: isRelevant) {
            do { articles += try await search(query.searchPhrase, language: languages.first ?? "en") } catch is CancellationError { throw CancellationError() } catch { failure = failure ?? error }
        }
        // Unrelated articles plus a failed lookup is not proof that no photograph exists.
        if !articles.contains(where: isRelevant), let failure { throw failure }
        let credits = try await licenses(for: articles.map(\.file))
        return articles.compactMap { article in
            guard let info = credits[article.file.replacing("_", with: " ")] else { return nil }
            var candidate = article.placeholder
            candidate.url = info.url
            candidate.page = info.page
            candidate.author = info.author
            candidate.license = info.license
            candidate.licenseURL = info.licenseURL
            candidate.width = info.width
            candidate.height = info.height
            return candidate
        }
    }

    private static let supportedLanguages: Set<String> = ["es", "en", "fr", "it", "de", "pt", "ca", "gl", "eu", "nl", "pl", "ja", "zh", "ko", "th", "tr", "el", "sv", "da"]

    private static func language(of name: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(name)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence > 0.6 else { return nil }
        return language.rawValue
    }

    static func titles(for query: DishImageQuery) -> [String] {
        var titles: [String] = []
        let bare = PriceParser.clean(query.name)
        let core = bare.split(separator: /\s+(?:con|with|avec|mit|y|and)\s+/.ignoresCase(), maxSplits: 1).first.map(String.init) ?? bare
        for variant in [bare, core] {
            // Article titles are sentence case and usually singular.
            let sentence = variant.prefix(1).uppercased() + variant.dropFirst().lowercased()
            titles.append(sentence)
            let words = sentence.split(separator: " ")
            if let first = words.first, first.count > 4, first.hasSuffix("s"), !first.hasSuffix("ss") {
                titles.append(([String(first.dropLast())] + words.dropFirst().map(String.init)).joined(separator: " "))
            }
        }
        var seen = Set<String>()
        return Array(titles.filter { $0.count > 2 && !$0.contains("|") && seen.insert($0).inserted }.prefix(8))
    }

    // MARK: Requests

    private struct Article {
        var title: String
        var file: String
        var keywords: [String]
        var reliability: Double

        var placeholder: ImageCandidate {
            ImageCandidate(url: URL(string: "https://commons.wikimedia.org")!, provider: "Wikimedia Commons", title: title, keywords: keywords, reliability: reliability)
        }
    }

    private struct Response: Decodable {
        struct Query: Decodable {
            struct Move: Decodable { var from: String; var to: String }
            struct Page: Decodable {
                var title: String
                var index: Int?
                var pageimage: String?
                var description: String?
                var pageprops: [String: String]?
                var imageinfo: [ImageInfo]?
            }
            var normalized: [Move]?
            var redirects: [Move]?
            var pages: [Page]?
        }
        struct ImageInfo: Decodable {
            struct Value: Decodable {
                var value: String?
                init(from decoder: any Decoder) throws {
                    // Commons mixes strings and numbers in this field.
                    enum Key: CodingKey { case value }
                    value = try? decoder.container(keyedBy: Key.self).decode(String.self, forKey: .value)
                }
            }
            var url: URL
            var thumburl: URL?
            var descriptionurl: URL
            var width: Int
            var height: Int
            var mime: String
            var extmetadata: [String: Value]?
        }
        var query: Query?
        var error: [String: AnyDecodable]?
    }

    private struct AnyDecodable: Decodable { init(from decoder: any Decoder) throws {} }

    private func call(_ host: String, _ parameters: [String: String]) async throws -> Response.Query? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/w/api.php"
        let all = parameters.merging(["action": "query", "format": "json", "formatversion": "2"]) { current, _ in current }
        components.queryItems = all.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw HTTPError.invalidResponse }
        let response = try await client.json(Response.self, from: url)
        if response.error != nil { throw HTTPError.rateLimited(retryAfter: nil) }
        return response.query
    }

    private func lookUp(titles: [String], language: String) async throws -> [Article] {
        guard !titles.isEmpty else { return [] }
        let query = try await call("\(language).wikipedia.org", [
            "titles": titles.joined(separator: "|"), "redirects": "1", "prop": "pageimages|description|pageprops", "piprop": "name", "pilicense": "free", "pilimit": "10", "ppprop": "disambiguation",
        ])
        // A redirect means the requested name is an accepted name for the article, so keep both.
        var aliases: [String: [String]] = [:]
        for move in (query?.redirects ?? []) + (query?.normalized ?? []) { aliases[move.to, default: []].append(move.from) }
        return (query?.pages ?? []).compactMap { page in
            guard let file = page.pageimage, page.pageprops?["disambiguation"] == nil else { return nil }
            return Article(title: page.title, file: file, keywords: (aliases[page.title] ?? []) + [page.description].compactMap { $0 }, reliability: 0.96)
        }
    }

    private func search(_ phrase: String, language: String) async throws -> [Article] {
        let query = try await call("\(language).wikipedia.org", [
            "generator": "search", "gsrsearch": phrase, "gsrlimit": "4", "prop": "pageimages|description|pageprops", "piprop": "name", "pilicense": "free", "ppprop": "disambiguation",
        ])
        return (query?.pages ?? []).sorted { ($0.index ?? 0) < ($1.index ?? 0) }.compactMap { page in
            guard let file = page.pageimage, page.pageprops?["disambiguation"] == nil else { return nil }
            return Article(title: page.title, file: file, keywords: [page.description].compactMap { $0 }, reliability: 0.9)
        }
    }

    private struct Credit {
        var url: URL, page: URL, author: String?, license: String, licenseURL: URL?, width: Int, height: Int
    }

    private func licenses(for files: [String]) async throws -> [String: Credit] {
        guard !files.isEmpty else { return [:] }
        let query = try await call("commons.wikimedia.org", [
            "titles": files.map { "File:" + $0 }.joined(separator: "|"), "prop": "imageinfo", "iiprop": "url|size|mime|extmetadata", "iiurlwidth": "960", "iiextmetadatafilter": "LicenseShortName|LicenseUrl|Artist",
        ])
        var result: [String: Credit] = [:]
        for page in query?.pages ?? [] {
            guard let info = page.imageinfo?.first, ["image/jpeg", "image/png", "image/webp"].contains(info.mime),
                  let license = info.extmetadata?["LicenseShortName"]?.value, ImageLicense.isReusable(license) else { continue }
            let name = page.title.split(separator: ":", maxSplits: 1).last.map(String.init) ?? page.title
            result[name.replacing("_", with: " ")] = Credit(
                url: info.thumburl ?? info.url, page: info.descriptionurl,
                author: info.extmetadata?["Artist"]?.value.map(ImageLicense.plainText),
                license: license, licenseURL: info.extmetadata?["LicenseUrl"]?.value.flatMap(URL.init(string:)),
                width: info.width, height: info.height
            )
        }
        return result
    }
}

enum ImageLicense {
    /// Accepts licences that allow commercial use and cropping. Anything unknown is refused.
    static func isReusable(_ license: String) -> Bool {
        let value = license.lowercased()
        if value.contains("nc") && value.contains("cc") || value.contains("nd") && value.contains("cc") { return false }
        return value.hasPrefix("cc by") || value.hasPrefix("cc0") || value.hasPrefix("public domain") || value == "pdm" || value.hasPrefix("no restrictions")
    }

    static func plainText(_ html: String) -> String {
        let text = html.replacing(/<[^>]+>/, with: "").replacing("&amp;", with: "&").replacing("&#160;", with: " ").replacing("&nbsp;", with: " ").replacing("&quot;", with: "\"")
        return String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(80))
    }
}
