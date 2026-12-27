import Foundation

/// AltLoad's settings in one file, to bring back after a reinstall or on a new iPhone.
///
/// Pairing files never go in, and passwords and signing keys only when the user asks, locked
/// the way `AccountFile` does it: a backup often ends up in iCloud Drive or a chat.
@MainActor
enum Backup {
    /// A property list, so Files can always pick it and dates and data stay what they are.
    private static let format = "altload-backup"
    private static let version = 1
    private static let maxSize = 20 * 1024 * 1024

    private enum Kind { case string, bool, int, strings, map, mapOfStrings, data }

    /// What's saved, by its UserDefaults key. Only these are read from a file, and only
    /// when they hold what AltLoad itself would have saved.
    private static let settings: [String: Kind] = {
        var keys: [String: Kind] = [
            "anisette.url": .string, "signing.certificateName": .string, "refresh.mode": .string,
            "store.selected": .string, "vpn.targetIP": .string,
            "autoRefresh.enabled": .bool, "vpn.pauseToSwitch": .bool, "signIn.handOver": .bool,
            "vpn.keepAnswering": .bool, "altserver.enabled": .bool, "altserver.keepAwake": .bool,
            "update.automatic": .bool, "reminder.enabled": .bool, "reminder.daysBefore": .int, "keepAlive.audio": .bool, "keepAlive.location": .bool,
            "install.extensionsMode": .int, "install.openAfter": .bool, "install.review": .bool, "icons.simple": .bool, "appearance.accent": .string, "appearance.sounds": .bool, "location.drift": .bool, "location.routeEnd": .string, "apps.notes": .map, "mobileData.method": .string,
            "entitlements.enabled": .strings, "jit.pinned": .strings,
            "entitlements.overrides": .mapOfStrings,
            "account.teamSelection": .map, "jit.scriptForApp": .map, "jit.knownApps": .map,
            "location.places": .data, "install.pinnedVersions": .data,
        ]
        for store in StoreApp.allCases { keys[store.sourceDefaultsKey] = .string }
        return keys
    }()

    private static let appsKey = "installed.apps"
    private static let signInKey = "lockedSignIn"

    private static func support(_ path: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/\(path)", isDirectory: true)
    }

    // MARK: - Saving

    /// Writes the backup to a temporary file, ready to share. `signIn` is what
    /// `AccountFile.locked(with:)` gave.
    static func make(signIn: Data? = nil) throws -> URL {
        let defaults = UserDefaults.standard
        var saved: [String: Any] = [:]
        for (key, kind) in settings {
            if let value = defaults.object(forKey: key), isValid(value, kind, key: key) { saved[key] = value }
        }
        let sources = AppSources.shared.urls
        var root: [String: Any] = [
            "format": format,
            "version": version,
            "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "date": Date.now,
            "settings": saved,
            "accounts": AppleIDStore.accounts,
            "defaultAccount": AppleIDStore.email,
            "sources": sources.filter { !$0.isFileURL }.map(\.absoluteString),
            "sourceFiles": files(in: support("sources"), named: Set(sources.filter(\.isFileURL).map(\.lastPathComponent))),
            "scripts": files(in: support("JIT Scripts"), withExtension: "js"),
        ]
        root[signInKey] = signIn
        // Deactivated apps aren't on the iPhone, so there's nothing to refresh.
        let apps = InstallController.shared.apps.filter { !InstallController.shared.deactivated.contains($0.bundleID) }
        if !apps.isEmpty { root["apps"] = try JSONEncoder().encode(apps) }

        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
        let day = Date.now.formatted(.iso8601.year().month().day())
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("AltLoad Backup \(day).plist")
        try data.write(to: file, options: .atomic)
        AppLog.shared.info(.app, "Made a backup")
        return file
    }

    private static func files(in folder: URL, named names: Set<String>? = nil, withExtension ext: String? = nil) -> [String: Data] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.reduce(into: [:]) { result, file in
            if let names, !names.contains(file.lastPathComponent) { return }
            if let ext, file.pathExtension.lowercased() != ext { return }
            result[file.lastPathComponent] = try? Data(contentsOf: file)
        }
    }

    // MARK: - Reading

    /// A backup that has been read and checked, and nothing more yet.
    struct Contents: Identifiable {
        let id = UUID()
        let date: Date?
        let accounts: [String]
        let defaultAccount: String
        let sources: [URL]
        let apps: [InstalledApp]
        /// Passwords and signing keys, for `AccountFile.open`.
        let signIn: Data?
        fileprivate let settings: [String: Any]
        fileprivate let sourceFiles: [String: Data]
        fileprivate let scripts: [String: Data]

        var sourceCount: Int { sources.count + sourceFiles.count }
    }

    enum BackupError: LocalizedError {
        case notABackup, tooNew
        var errorDescription: String? {
            switch self {
            case .notABackup: String(localized: "That file isn't an AltLoad backup.")
            case .tooNew: String(localized: "That backup was made with a newer AltLoad. Update AltLoad, then try again.")
            }
        }
    }

    static func read(_ url: URL) throws -> Contents {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Coordinated, so a file still downloading from iCloud Drive arrives whole.
        var data: Data?
        var failure: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { readable in
            let size = (try? readable.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if size <= maxSize { data = try? Data(contentsOf: readable) }
        }
        if let failure { throw failure }
        return try parse(data ?? Data())
    }

    static func parse(_ data: Data) throws -> Contents {
        guard let root = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              root["format"] as? String == format, let made = root["version"] as? Int else { throw BackupError.notABackup }
        guard made <= version else { throw BackupError.tooNew }
        let saved = root["settings"] as? [String: Any] ?? [:]
        let emails = (root["accounts"] as? [String] ?? []).filter(isEmail)
        let first = root["defaultAccount"] as? String ?? ""
        return Contents(
            date: root["date"] as? Date,
            accounts: emails,
            defaultAccount: isEmail(first) ? first : "",
            sources: (root["sources"] as? [String] ?? []).compactMap(URL.init(string:)).filter { $0.scheme == "https" && $0.host() != nil },
            apps: ((root["apps"] as? Data).flatMap { try? JSONDecoder().decode([InstalledApp].self, from: $0) } ?? []).filter {
                // The IPA's name is used as a path in the cache.
                !($0.ipaFile ?? "").contains("/") && $0.ipaFile != ".."
            },
            signIn: root[signInKey] as? Data,
            settings: saved.filter { key, value in settings[key].map { isValid(value, $0, key: key) } ?? false },
            sourceFiles: safeFiles(root["sourceFiles"], withExtension: "json").filter { name, data in
                (try? AppSources.parse(data, url: URL(fileURLWithPath: "/\(name)"))) != nil
            },
            scripts: safeFiles(root["scripts"], withExtension: "js").filter { String(data: $1, encoding: .utf8) != nil })
    }

    /// Plain file names only: nothing in the file may choose a folder.
    private static func safeFiles(_ value: Any?, withExtension ext: String) -> [String: Data] {
        (value as? [String: Data] ?? [:]).filter { name, _ in
            !name.contains("/") && !name.hasPrefix(".") && name.count <= 200 && (name as NSString).pathExtension.lowercased() == ext
        }
    }

    private static func isEmail(_ text: String) -> Bool {
        text.contains("@") && text.count < 255 && !text.contains(where: { $0.isWhitespace || $0.isNewline })
    }

    private static func isValid(_ value: Any, _ kind: Kind, key: String) -> Bool {
        switch kind {
        case .bool: value is Bool
        case .int: value is Int
        case .strings: value is [String]
        case .map: value is [String: String]
        case .mapOfStrings: value is [String: [String]]
        case .data: value is Data
        case .string: (value as? String).map { isValid($0, key: key) } ?? false
        }
    }

    private static func isValid(_ text: String, key: String) -> Bool {
        if key == "vpn.targetIP" {
            var address = in_addr()
            return inet_pton(AF_INET, text, &address) == 1
        }
        if key == "anisette.url" { return text == AnisetteServers.automatic || isHTTPS(text) }
        if key == AccentColor.key { return text.count == 6 && text.allSatisfy(\.isHexDigit) }
        if key.hasSuffix(".sourceURL") { return isHTTPS(text) }
        if key == "signing.certificateName" { return text.count <= CertificateName.maxLength }
        return text.count < 500
    }

    private static func isHTTPS(_ text: String) -> Bool {
        URL(string: text).map { $0.scheme == "https" && $0.host() != nil } ?? false
    }

    // MARK: - Restoring

    /// Puts a backup back. Apple IDs, sources and apps are added to the ones here; other
    /// settings take the place of the ones here. AltLoad has to be closed right after
    /// (`AppLanguage.closeApp`), as screens keep the settings they read at launch.
    static func restore(_ contents: Contents, withApps: Bool) throws {
        let defaults = UserDefaults.standard
        try write(contents.sourceFiles, to: support("sources"))
        try write(contents.scripts, to: support("JIT Scripts"))
        for (key, value) in contents.settings { defaults.set(value, forKey: key) }

        let mine = AppleIDStore.email
        for account in contents.accounts { AppleIDStore.email = account }
        let chosen = mine.isEmpty ? (contents.defaultAccount.isEmpty ? contents.accounts.first ?? "" : contents.defaultAccount) : mine
        if !chosen.isEmpty { AppleIDStore.email = chosen }

        let files = contents.sourceFiles.keys.sorted().map { support("sources").appendingPathComponent($0) }
        for url in contents.sources + files where !AppSources.shared.contains(url) { AppSources.shared.urls.append(url) }

        if withApps {
            // Read from the settings: this also runs before the install controller exists.
            let here = defaults.data(forKey: appsKey).flatMap { try? JSONDecoder().decode([InstalledApp].self, from: $0) } ?? []
            let known = Set(here.map(\.bundleID))
            let all = here + contents.apps.filter { !known.contains($0.bundleID) }
            defaults.set(try JSONEncoder().encode(all), forKey: appsKey)
        }
        defaults.synchronize()
        AppLog.shared.info(.app, "Restored a backup: \(contents.accounts.count) Apple IDs, \(contents.sourceCount) sources\(withApps ? ", \(contents.apps.count) apps" : "")")
    }

    /// Files already here keep their place; AltLoad's own copy may be newer.
    private static func write(_ files: [String: Data], to folder: URL) throws {
        guard !files.isEmpty else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, data) in files {
            let file = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: file.path) { try data.write(to: file, options: .atomic) }
        }
    }
}
