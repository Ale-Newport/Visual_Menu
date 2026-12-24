import Foundation

public enum HTTPError: Error, Equatable, Sendable {
    case offline
    case status(Int)
    case rateLimited(retryAfter: TimeInterval?)
    case invalidResponse
    case tooLarge
}

public protocol HTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// `URLSession` with polite defaults: identification, per-host spacing, retries and a size ceiling.
public struct NetworkClient: HTTPClient {
    public static let maximumBytes = 25_000_000

    private let session: URLSession
    private let userAgent: String
    private let gate: HostGate
    private let retries: Int

    /// - Parameter contact: Public contact page or address. Wikimedia asks high-volume clients to provide one.
    public init(appVersion: String = "1.0", contact: String? = nil, retries: Int = 2, gate: HostGate = HostGate(), configuration: URLSessionConfiguration? = nil) {
        let configuration = configuration ?? {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 15
            configuration.timeoutIntervalForResource = 60
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            configuration.waitsForConnectivity = false
            configuration.httpMaximumConnectionsPerHost = 4
            return configuration
        }()
        session = URLSession(configuration: configuration)
        userAgent = "VisualMenu/\(appVersion) (iOS\(contact.map { "; \($0)" } ?? ""))"
        self.gate = gate
        self.retries = retries
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        if request.value(forHTTPHeaderField: "User-Agent") == nil { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        let host = request.url?.host() ?? ""
        var attempt = 0
        while true {
            try Task.checkCancellation()
            try await gate.enter(host)
            do {
                let (data, response) = try await session.data(for: request)
                await gate.leave(host)
                guard let response = response as? HTTPURLResponse else { throw HTTPError.invalidResponse }
                switch response.statusCode {
                case 200..<300:
                    guard data.count <= Self.maximumBytes else { throw HTTPError.tooLarge }
                    return (data, response)
                case 429, 503:
                    let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                    await gate.coolDown(host, for: min(retryAfter ?? 4, 60))
                    // Long waits are the caller's problem; short ones are worth sitting out.
                    guard attempt < retries, retryAfter ?? 0 <= 8 else { throw HTTPError.rateLimited(retryAfter: retryAfter) }
                case 500...:
                    guard attempt < retries else { throw HTTPError.status(response.statusCode) }
                default:
                    throw HTTPError.status(response.statusCode)
                }
            } catch let error as URLError {
                await gate.leave(host)
                if error.code == .cancelled { throw CancellationError() }
                if [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(error.code) { throw HTTPError.offline }
                guard attempt < retries, [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code) else { throw error }
            }
            attempt += 1
            try await Task.sleep(for: .milliseconds(400 * (1 << attempt)))
        }
    }
}

/// Limits how many requests run per host and pauses hosts that ask us to slow down.
public actor HostGate {
    private let limit: Int
    private var active: [String: Int] = [:]
    private var blockedUntil: [String: ContinuousClock.Instant] = [:]

    public init(limit: Int = 3) {
        self.limit = limit
    }

    func enter(_ host: String) async throws {
        while true {
            try Task.checkCancellation()
            if let until = blockedUntil[host], until > .now {
                // A dish should show its fallback and offer a retry rather than spin for a minute.
                let wait = ContinuousClock.now.duration(to: until)
                guard wait <= .seconds(8) else { throw HTTPError.rateLimited(retryAfter: TimeInterval(wait.components.seconds)) }
                try await Task.sleep(until: until, clock: .continuous)
                continue
            }
            if active[host, default: 0] < limit {
                active[host, default: 0] += 1
                return
            }
            try await Task.sleep(for: .milliseconds(40))
        }
    }

    func leave(_ host: String) {
        active[host, default: 1] -= 1
    }

    func coolDown(_ host: String, for seconds: TimeInterval) {
        blockedUntil[host] = .now + .seconds(seconds)
    }
}

extension HTTPClient {
    func json<T: Decodable>(_ type: T.Type, from url: URL, headers: [String: String] = [:]) async throws -> T {
        var request = URLRequest(url: url)
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        let (data, _) = try await data(for: request)
        return try JSONDecoder().decode(type, from: data)
    }
}
