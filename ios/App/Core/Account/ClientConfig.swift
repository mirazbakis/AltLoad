import AltLoadFFI
import Foundation

/// What a sign-in tells Apple about the device it comes from, set by hand in
/// Settings › Anisette › Client Config. The fields have the names SideStore's file gives
/// them, so either app reads the other's. An empty one is AltLoad's own value.
struct ClientConfig: Equatable {
    enum Field: String, CaseIterable {
        case clientInfo, userAgent, customDeviceID, customLocalUserID, customSerialNumber
        case customRoutingInfo, customLocale, customTimeZone, customXcodeVersion

        var header: String {
            switch self {
            case .clientInfo: "X-Mme-Client-Info"
            case .userAgent: "User-Agent"
            case .customDeviceID: "X-Mme-Device-Id"
            case .customLocalUserID: "X-Apple-I-MD-LU"
            case .customSerialNumber: "X-Apple-I-SRL-NO"
            case .customRoutingInfo: "X-Apple-I-MD-RINFO"
            case .customLocale: "X-Apple-Locale"
            case .customTimeZone: "X-Apple-I-TimeZone"
            case .customXcodeVersion: "X-Xcode-Version"
            }
        }

        /// The other names files have for it.
        fileprivate var aliases: [String] {
            switch self {
            case .clientInfo: ["client_info"]
            case .userAgent: ["user_agent"]
            case .customDeviceID: ["custom_device_id", "deviceUniqueIdentifier"]
            case .customLocalUserID: ["custom_local_user_id", "localUserID"]
            case .customSerialNumber: ["custom_serial_number", "serialNumber"]
            case .customRoutingInfo: ["custom_routing_info", "routingInfo"]
            case .customLocale: ["custom_locale", "locale"]
            case .customTimeZone: ["custom_time_zone", "timeZone"]
            case .customXcodeVersion: ["custom_xcode_version", "xcodeVersion"]
            }
        }

        /// Whether Apple takes a sign-in with another value for another device.
        var isTheDevice: Bool {
            [.clientInfo, .customDeviceID, .customLocalUserID, .customSerialNumber].contains(self)
        }
    }

    enum Problem: LocalizedError {
        case notAConfig, cannotBeSent(String), noAnswer

        var errorDescription: String? {
            switch self {
            case .notAConfig: String(localized: "That file isn't a client config.")
            case .cannotBeSent(let header): String(localized: "\(header) can only have plain letters, digits and signs, on one line.")
            case .noAnswer: String(localized: "No anisette server answered.")
            }
        }
    }

    private var values: [Field: String] = [:]

    subscript(field: Field) -> String {
        get { values[field] ?? "" }
        set { values[field] = newValue.isEmpty ? nil : newValue }
    }

    var isEmpty: Bool { trimmed.values.isEmpty }

    var trimmed: ClientConfig {
        var copy = ClientConfig()
        for (field, value) in values { copy[field] = value.trimmingCharacters(in: .whitespacesAndNewlines) }
        return copy
    }

    func isAnotherDevice(than other: ClientConfig) -> Bool {
        Field.allCases.contains { $0.isTheDevice && trimmed[$0] != other.trimmed[$0] }
    }

    init() {}

    private init(_ names: [String: Any]) {
        for field in Field.allCases {
            self[field] = ([field.rawValue] + field.aliases).lazy.compactMap { names[$0] as? String }.first ?? ""
        }
    }

    // MARK: - Files

    init(file data: Data) throws {
        guard let names = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Problem.notAConfig }
        self.init(names)
        guard !isEmpty else { throw Problem.notAConfig }
    }

    private var names: [String: String] {
        Dictionary(uniqueKeysWithValues: trimmed.values.map { ($0.key.rawValue, $0.value) })
    }

    /// A file to share. SideStore only reads one with a client info and a user agent.
    func file() throws -> URL {
        var names = names
        names["clientInfo"] = names["clientInfo"] ?? PairingDestination.clientInfo
        names["userAgent"] = names["userAgent"] ?? PairingDestination.userAgent
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("anisette-config.json")
        try JSONSerialization.data(withJSONObject: names, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: url, options: .atomic)
        return url
    }

    // MARK: - Saving

    private static let key = "anisette.clientConfig"

    static var saved: ClientConfig { ClientConfig(UserDefaults.standard.dictionary(forKey: key) ?? [:]) }

    /// Keeps it and signs in with it from now on.
    func save() throws {
        if let bad = Field.allCases.first(where: { !trimmed[$0].utf8.allSatisfy { (0x20...0x7E).contains($0) } }) {
            throw Problem.cannotBeSent(bad.header)
        }
        UserDefaults.standard.set(names, forKey: Self.key)
        use()
    }

    /// Hands it to the core. Needed once each time AltLoad opens.
    func use() {
        guard let json = try? JSONSerialization.data(withJSONObject: names) else { return }
        _ = altload_set_client_config(String(decoding: json, as: UTF8.self))
    }

    /// What the first of these anisette servers that answers calls itself.
    static func ofServer(_ servers: [String]) async throws -> (host: String, config: ClientConfig) {
        for server in servers {
            guard let url = URL(string: server + "/v3/client_info"),
                  let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 8)),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let config = try? ClientConfig(file: data) else { continue }
            return (url.host() ?? server, config)
        }
        throw Problem.noAnswer
    }
}
