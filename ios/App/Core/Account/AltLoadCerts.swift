import Foundation

/// The certificates published on the AltLoad site, the same list the Installs page
/// shows. Each one is a signing certificate (.p12) and its provisioning profile, which
/// AltLoad downloads so a custom IPA can be signed with it.
enum AltLoadCerts {
    static let site = URL(string: "https://altload.org")!

    /// One certificate offered on the site, labelled the way the Installs page labels it.
    struct Listed: Identifiable, Decodable, Equatable {
        let slug: String
        /// "Team Name (bundle.id)".
        let title: String?
        let bundleId: String?
        let status: String?

        var id: String { slug }
        /// Shown to the user, like on the Installs page.
        var name: String {
            if let bundleId, !bundleId.isEmpty {
                if let title, title.hasSuffix("(\(bundleId))") { return title }
                return bundleId
            }
            return slug
        }
        /// Whether this one's certificate hasn't been reported revoked.
        var looksValid: Bool { (status ?? "valid") == "valid" }
    }

    private struct Index: Decodable { let slots: [Listed] }

    /// The certificates on the site, newest-first the way the page lists them.
    static func list() async throws -> [Listed] {
        var request = URLRequest(url: site.appendingPathComponent("installs/index.json"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.http(http.statusCode)
        }
        return try JSONDecoder().decode(Index.self, from: data).slots
    }

    /// Downloads one certificate's .p12 and .mobileprovision.
    static func download(_ slug: String) async throws -> (p12: Data, profile: Data) {
        async let p12 = fetch(slug, "cert.p12")
        async let profile = fetch(slug, "profile.mobileprovision")
        return (try await p12, try await profile)
    }

    private static func fetch(_ slug: String, _ name: String) async throws -> Data {
        let url = site.appendingPathComponent("certs/\(slug)/\(name)")
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.http(http.statusCode)
        }
        return data
    }

    enum Failure: LocalizedError {
        case http(Int)
        var errorDescription: String? {
            switch self {
            case .http(let code): String(localized: "The AltLoad site answered with an error (\(code)). Try again in a moment.")
            }
        }
    }
}
