import Foundation

/// Searches openly licensed photographs through Openverse.
///
/// Anonymous access is limited to a handful of searches per day, so this runs last and backs off when the quota
/// is gone. A backend holding registered credentials can stand in for the public endpoint.
public struct OpenverseProvider: DishImageProvider {
    public let name = "Openverse"
    private let client: any HTTPClient
    private let endpoint: URL
    private let quota = Quota()

    public init(client: any HTTPClient, endpoint: URL = URL(string: "https://api.openverse.org/v1/images/")!) {
        self.client = client
        self.endpoint = endpoint
    }

    private actor Quota {
        private var exhaustedUntil: Date?
        var isExhausted: Bool { exhaustedUntil.map { $0 > .now } ?? false }
        func exhaust(for seconds: TimeInterval) { exhaustedUntil = .now + seconds }
    }

    private struct Response: Decodable {
        struct Tag: Decodable { var name: String? }
        struct Item: Decodable {
            var title: String?
            var url: URL
            var thumbnail: URL?
            var foreign_landing_url: URL?
            var creator: String?
            var license: String
            var license_version: String?
            var license_url: URL?
            var provider: String?
            var width: Int?
            var height: Int?
            var tags: [Tag]?
            var mature: Bool?
        }
        var results: [Item]
    }

    public func candidates(for query: DishImageQuery) async throws -> [ImageCandidate] {
        guard await !quota.isExhausted else { return [] }
        let url = endpoint.appending(queryItems: [
            URLQueryItem(name: "q", value: query.searchPhrase), URLQueryItem(name: "license_type", value: "commercial,modification"), URLQueryItem(name: "page_size", value: "10"), URLQueryItem(name: "mature", value: "false"),
        ])
        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await client.data(for: URLRequest(url: url))
        } catch HTTPError.rateLimited(let retryAfter) {
            await quota.exhaust(for: retryAfter ?? 3600)
            return []
        } catch HTTPError.status(401) {
            await quota.exhaust(for: 3600)
            return []
        }
        if response.value(forHTTPHeaderField: "x-ratelimit-available-anon_search") == "0" { await quota.exhaust(for: 6 * 3600) }
        return try JSONDecoder().decode(Response.self, from: data).results.compactMap { item in
            let license = item.license == "cc0" || item.license == "pdm" ? (item.license == "cc0" ? "CC0" : "Public domain") : "CC \(item.license.uppercased()) \(item.license_version ?? "")".trimmingCharacters(in: .whitespaces)
            guard item.mature != true, ImageLicense.isReusable(license) else { return nil }
            return ImageCandidate(
                url: item.url, provider: item.provider.map { "Openverse · \($0.capitalized)" } ?? "Openverse", title: item.title ?? "", keywords: (item.tags ?? []).compactMap(\.name),
                page: item.foreign_landing_url, author: item.creator, license: license, licenseURL: item.license_url, width: item.width, height: item.height, reliability: 0.88
            )
        }
    }
}
