import Foundation

/// Requests illustrations from the project's own server, which holds the provider credentials.
///
/// The app sends structured facts rather than a prompt, so the endpoint cannot be used as a general image generator.
public struct BackendImageGenerator: DishImageGenerator {
    private let client: any HTTPClient
    private let baseURL: URL

    public init(client: any HTTPClient, baseURL: URL) {
        self.client = client
        self.baseURL = baseURL
    }

    struct Payload: Codable, Equatable {
        var name: String
        var details: String?
        var cuisine: String?
        var ingredients: [String]
        var version = 1
    }

    static func payload(for query: DishImageQuery) -> Payload {
        // Only ingredients the menu states are passed on; typical ones could be wrong for this kitchen.
        return Payload(name: String(query.name.prefix(120)), details: query.details.map { String($0.prefix(300)) }, cuisine: query.cuisine ?? query.match?.dish.cuisine, ingredients: StatedIngredients.extract(from: query.details))
    }

    public func generate(for query: DishImageQuery) async throws -> GeneratedImage {
        var request = URLRequest(url: baseURL.appending(path: "v1/dish-images"), timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        request.httpBody = try encoder.encode(Self.payload(for: query))
        let (data, response) = try await client.data(for: request)
        guard response.mimeType?.hasPrefix("image/") == true, !data.isEmpty else { throw HTTPError.invalidResponse }
        return GeneratedImage(data: data, provider: response.value(forHTTPHeaderField: "X-Image-Provider") ?? "AI")
    }
}
