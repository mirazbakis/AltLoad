import AltLoadFFI
import Foundation

/// What's inside an IPA, read by the core without installing it (explore.rs).
struct AppContents: Decodable, Equatable, Sendable {
    struct File: Decodable, Equatable, Identifiable, Sendable {
        let path: String
        let size: Int64
        var id: String { path }
    }

    let files: [File]
    let bundleId: String
    let version: String
    let build: String
    let minimum: String
    let privacy: [String: String]
    let entitlements: PlistValue
    let libraries: [String]
    let extensions: Int

    var entitlementValues: [String: PlistValue] {
        if case .dictionary(let values) = entitlements { return values }
        return [:]
    }

    static func read(_ ipa: URL) async throws -> AppContents {
        try await Task.detached(priority: .userInitiated) {
            guard let raw = altload_ipa_describe(ipa.path) else { throw ReadError(message: String(localized: "Couldn't read the IPA.")) }
            defer { altload_string_free(raw) }
            let data = Data(String(cString: raw).utf8)
            if let failed = try? JSONDecoder().decode([String: String].self, from: data), let message = failed["error"] {
                throw ReadError(message: message)
            }
            return try JSONDecoder().decode(AppContents.self, from: data)
        }.value
    }

    /// Unpacks one file to look at or share.
    static func extract(_ path: String, from ipa: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("app-contents", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent((path as NSString).lastPathComponent)
            try? FileManager.default.removeItem(at: file)
            if let failed = altload_ipa_extract(ipa.path, path, file.path) {
                defer { altload_string_free(failed) }
                throw ReadError(message: String(cString: failed))
            }
            return file
        }.value
    }

    struct ReadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}

/// What a source says an app may use, for its page and to compare with what's in it.
struct DeclaredPermissions: Equatable, Sendable {
    var entitlements: [String] = []
    /// By the Info.plist name without NS and UsageDescription: "Camera".
    var privacy: [String: String] = [:]
    var isEmpty: Bool { entitlements.isEmpty && privacy.isEmpty }
}

/// Permissions in words people know.
enum PermissionNames {
    static func privacy(_ key: String) -> String {
        switch bare(key) {
        case "Camera": String(localized: "Camera")
        case "Microphone": String(localized: "Microphone")
        case "PhotoLibrary": String(localized: "Photos")
        case "PhotoLibraryAdd": String(localized: "Saving to Photos")
        case "LocationWhenInUse", "Location", "LocationAlways", "LocationAlwaysAndWhenInUse", "LocationUsage": String(localized: "Location")
        case "Contacts": String(localized: "Contacts")
        case "Calendars", "CalendarsFullAccess", "CalendarsWriteOnlyAccess": String(localized: "Calendars")
        case "Reminders", "RemindersFullAccess": String(localized: "Reminders")
        case "LocalNetwork": String(localized: "Local network")
        case "BluetoothAlways", "BluetoothPeripheral": String(localized: "Bluetooth")
        case "FaceID": String(localized: "Face ID")
        case "Motion": String(localized: "Motion and fitness")
        case "SpeechRecognition": String(localized: "Speech recognition")
        case "UserTracking": String(localized: "Tracking across apps")
        case "AppleMusic": String(localized: "Media and Apple Music")
        case "HealthShare", "HealthUpdate": String(localized: "Health data")
        case let other: other
        }
    }

    static func bare(_ key: String) -> String {
        var name = key
        if name.hasPrefix("NS") { name.removeFirst(2) }
        if name.hasSuffix("UsageDescription") { name.removeLast("UsageDescription".count) }
        return name
    }

    /// Every signed app has these, so they say nothing about it.
    static let ordinary: Set<String> = [
        "application-identifier", "com.apple.developer.team-identifier", "get-task-allow", "keychain-access-groups", "beta-reports-active",
    ]
}

/// The look at a source's app between its download and its install: whether it's the file the
/// source describes, and what it may use.
@MainActor
final class InstallReview: ObservableObject {
    static let shared = InstallReview()
    /// Never shows anything, for a screen that's covered by another with the review on it.
    static let unused = InstallReview()

    struct Item: Identifiable {
        let id = UUID()
        let app: SourceApp
        let version: SourceVersion
        let ipa: URL
        let contents: AppContents
        let warnings: [String]
        /// Permissions it didn't have when it was last accepted.
        let new: Set<String>
    }

    @Published var item: Item?
    static let enabledKey = "install.review"
    private static let seenKey = "install.reviewed"
    private static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    private init() {}

    /// Shows the review, or goes straight on when there's nothing new to say.
    func start(_ app: SourceApp, _ version: SourceVersion, ipa: URL) async {
        guard !AppSources.isOurs(ipa), Self.isOn else { return InstallController.shared.begin(.ipa(ipa)) }
        guard let contents = try? await AppContents.read(ipa) else { return InstallController.shared.begin(.ipa(ipa)) }
        let warnings = Self.warnings(app, version, contents)
        let asked = Self.permissions(contents)
        let seen = Set((UserDefaults.standard.dictionary(forKey: Self.seenKey)?[app.bundleIdentifier] as? [String]) ?? [])
        let known = UserDefaults.standard.dictionary(forKey: Self.seenKey)?[app.bundleIdentifier] != nil
        if known, warnings.isEmpty, asked.isSubset(of: seen) { return InstallController.shared.begin(.ipa(ipa)) }
        item = Item(app: app, version: version, ipa: ipa, contents: contents, warnings: warnings, new: known ? asked.subtracting(seen) : [])
    }

    func accept(_ item: Item) {
        var seen = UserDefaults.standard.dictionary(forKey: Self.seenKey) ?? [:]
        seen[item.app.bundleIdentifier] = Array(Self.permissions(item.contents))
        UserDefaults.standard.set(seen, forKey: Self.seenKey)
        self.item = nil
        // The sheet has to be gone before the install opens.
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            InstallController.shared.begin(.ipa(item.ipa))
        }
    }

    static func permissions(_ contents: AppContents) -> Set<String> {
        Set(contents.privacy.keys.map(PermissionNames.bare)).union(Set(contents.entitlementValues.keys).subtracting(PermissionNames.ordinary))
    }

    private static func warnings(_ app: SourceApp, _ version: SourceVersion, _ contents: AppContents) -> [String] {
        var found: [String] = []
        // Some sources have no bundle IDs, and AltLoad makes one up for those.
        if !app.bundleIdentifier.hasPrefix("source."), contents.bundleId.caseInsensitiveCompare(app.bundleIdentifier) != .orderedSame {
            found.append(String(localized: "The source says this is \(app.bundleIdentifier), but the file is \(contents.bundleId)."))
        }
        let numbers = [contents.version, contents.build]
        if !numbers.contains(version.version), AppSources.isNewer(version.version, than: contents.version) || AppSources.isNewer(contents.version, than: version.version) {
            found.append(String(localized: "The source says version \(version.version), but the file is version \(contents.version)."))
        }
        if let said = version.size, said > 0, let real = try? FileManager.default.attributesOfItem(atPath: StoreCatalog.cacheDirectory.appendingPathComponent(fileName(app, version)).path)[.size] as? Int, real != said {
            let format = { (n: Int) in ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
            found.append(String(localized: "The source says \(format(said)), but the file is \(format(real))."))
        }
        if let declared = app.permissions {
            let missing = permissions(contents).subtracting(declared.entitlements).subtracting(declared.privacy.keys.map(PermissionNames.bare))
            if !missing.isEmpty {
                found.append(String(localized: "The source doesn't mention these: \(missing.sorted().map(PermissionNames.privacy).joined(separator: ", "))."))
            }
        }
        if let installed = AppSources.shared.installed(app), AppSources.isNewer(installed.version, than: contents.version) {
            found.append(String(localized: "You have version \(installed.version), which is newer. An older version may not open your data."))
        }
        if !contents.minimum.isEmpty, AppSources.isNewer(contents.minimum, than: ProcessInfo.processInfo.versionText) {
            found.append(String(localized: "Needs iOS \(contents.minimum) or later."))
        }
        return found
    }

    private static func fileName(_ app: SourceApp, _ version: SourceVersion) -> String {
        AppSources.cacheName(app, version)
    }

    /// Nil when the file is what the source promised, else why not. For the checksum there's
    /// no "install anyway": the file was damaged or changed on the way.
    nonisolated static func checksumProblem(_ file: URL, expected: String?) -> String? {
        guard let expected = expected?.lowercased().filter(\.isHexDigit), expected.count == 64 else { return nil }
        guard let raw = altload_sha256(file.path) else { return String(localized: "Couldn't check the download.") }
        defer { altload_string_free(raw) }
        return String(cString: raw) == expected ? nil
            : String(localized: "The download isn't the file the source describes (its SHA-256 is different), so it wasn't installed. Try again later or tell the source's owner.")
    }
}

extension ProcessInfo {
    var versionText: String {
        let v = operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
}
