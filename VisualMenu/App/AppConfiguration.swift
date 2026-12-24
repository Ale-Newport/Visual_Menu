import Foundation

/// Build-time configuration. Holds addresses only; secrets stay on the server.
struct AppConfiguration {
    var imageAPI: URL?
    var contact: String?
    var privacyPolicy: URL?
    var support: URL?
    var version: String

    init(info: [String: Any]) {
        func value(_ key: String) -> String? {
            let text = (info[key] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            return text.isEmpty || text.hasPrefix("$(") ? nil : text
        }
        func link(_ key: String) -> URL? { value(key).flatMap { URL(string: "https://\($0)") } }
        imageAPI = link("ImageAPIHost")
        contact = value("APIContact")
        privacyPolicy = link("PrivacyPolicyLocation")
        support = link("SupportLocation")
        version = value("CFBundleShortVersionString") ?? "1.0"
    }

    static let current = AppConfiguration(info: Bundle.main.infoDictionary ?? [:])
}
