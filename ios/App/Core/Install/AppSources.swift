import CryptoKit
import Foundation

/// An AltStore-format source the user added, and the apps it lists.
struct AppSource: Identifiable, Equatable, Sendable {
    let url: URL
    let name: String
    let iconURL: URL?
    let apps: [SourceApp]
    var news: [SourceNews] = []

    var id: String { url.absoluteString }
}

/// One app in a source. Versions are newest first.
struct SourceApp: Identifiable, Equatable, Sendable {
    let sourceURL: URL
    let name: String
    let bundleIdentifier: String
    let developer: String?
    let subtitle: String?
    let description: String?
    let iconURL: URL?
    let versions: [SourceVersion]
    var screenshots: [URL] = []
    /// Nil when the source says nothing about them.
    var permissions: DeclaredPermissions?
    /// Test versions, from the source's release channels. Never offered as an update.
    var betas: [SourceVersion] = []

    var id: String { "\(sourceURL.absoluteString)#\(bundleIdentifier)" }
    var latest: SourceVersion? { versions.first }
}

struct SourceVersion: Identifiable, Equatable, Sendable {
    let version: String
    let date: String?
    let downloadURL: URL
    let size: Int?
    let minOSVersion: String?
    let notes: String?
    var sha256: String?
    var buildVersion: String?
    var marketingVersion: String?

    var id: String { "\(version)#\(buildVersion ?? "")#\(downloadURL.absoluteString)" }
}

/// Sources the user added. Installing one of their apps downloads the IPA into the
/// cache and hands it to the same flow as an IPA from Files, so it refreshes the same way.
@MainActor
final class AppSources: ObservableObject {
    static let shared = AppSources()

    @Published private(set) var sources: [AppSource] = []
    /// Why a saved source couldn't be read, by its URL.
    @Published private(set) var errors: [String: String] = [:]
    /// Sources that didn't answer, and when the copy shown instead was saved.
    @Published private(set) var saved: [String: Date] = [:]
    @Published private(set) var loading = false
    /// The app being downloaded and how far along it is (0…1).
    @Published private(set) var download: (appID: String, fraction: Double)?

    private let urlsKey = "sources.urls"

    /// One tap to add, from the stores AltLoad already knows.
    static let suggestions: [(name: String, url: URL)] = [
        ("AltLoad", NewsFeed.ownSource),
        ("AltStore", URL(string: "https://apps.altstore.io")!),
        ("SideStore", URL(string: "https://apps.sidestore.io")!),
        ("Husk", URL(string: "https://raw.githubusercontent.com/Leviidev/Husk/main/altsource.json")!),
    ]

    private init() {}

    var urls: [URL] {
        get { (UserDefaults.standard.stringArray(forKey: urlsKey) ?? []).compactMap(URL.init(string:)) }
        set { UserDefaults.standard.set(newValue.map(\.absoluteString), forKey: urlsKey) }
    }

    func contains(_ url: URL) -> Bool {
        urls.contains { Self.sameSource($0, url) }
    }

    // MARK: - Loading

    /// Reads every saved source again, all at once.
    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let urls = urls
        var loaded: [String: AppSource] = [:]
        var failed: [String: String] = [:]
        var old: [String: Date] = [:]
        await withTaskGroup(of: (URL, Result<AppSource, Error>).self) { group in
            for url in urls {
                group.addTask {
                    do { return (url, .success(try await Self.fetchAgain(url))) } catch { return (url, .failure(error)) }
                }
            }
            for await (url, result) in group {
                switch result {
                case .success(let source): loaded[url.absoluteString] = source
                case .failure(let error):
                    failed[url.absoluteString] = error.localizedDescription
                    if let copy = Self.savedCopy(of: url) {
                        loaded[url.absoluteString] = copy.source
                        old[url.absoluteString] = copy.date
                    }
                }
            }
        }
        // Keep the order they were added in.
        sources = urls.compactMap { loaded[$0.absoluteString] }
        errors = failed
        saved = old
        for (url, message) in failed {
            AppLog.shared.error(.install, "Couldn't read source \(url): \(message)")
        }
    }

    /// Adds a .json source file: it's copied, and read from that copy from then on.
    func addFile(_ url: URL) async throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        // A file that says where it's published is added from there, so it stays current.
        if let online = Self.publishedURL(data), (try? await Self.fetch(online)) != nil {
            try await add(online.absoluteString)
            return
        }
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/sources", isDirectory: true)
        let name = Self.fileSafe(url.deletingPathExtension().lastPathComponent)
        let copy = folder.appendingPathComponent((name.isEmpty ? "Source" : name) + ".json")
        var source = try Self.parse(data, url: copy)
        if source.name == copy.absoluteString { source = AppSource(url: copy, name: name, iconURL: source.iconURL, apps: source.apps, news: source.news) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: copy, options: .atomic)
        remove(copy, deletingFile: false)
        urls.append(copy)
        sources.append(source)
        AppLog.shared.info(.install, "Added source file \(source.name) (\(source.apps.count) apps)")
    }

    private nonisolated static func publishedURL(_ data: Data) -> URL? {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        return (json?["sourceURL"] as? String).flatMap(normalize)
    }

    /// Checks the link really is a source before saving it.
    func add(_ input: String) async throws {
        guard let url = Self.normalize(input) else { throw SourceError.badLink }
        guard !contains(url) else { throw SourceError.alreadyAdded }
        let source = try await Self.fetch(url)
        urls.append(url)
        sources.append(source)
        errors[url.absoluteString] = nil
        AppLog.shared.info(.install, "Added source \(source.name) (\(source.apps.count) apps)")
    }

    func remove(_ url: URL, deletingFile: Bool = true) {
        if deletingFile, url.isFileURL {
            try? FileManager.default.removeItem(at: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("AltLoad/sources/\(url.lastPathComponent)"))
        }
        urls.removeAll { Self.sameSource($0, url) }
        sources.removeAll { Self.sameSource($0.url, url) }
        errors[url.absoluteString] = nil
    }

    // MARK: - Installed and updates

    /// AltLoad's record of this app, if it signed it. Signing may append the team ID.
    func installed(_ app: SourceApp) -> InstalledApp? {
        InstallController.shared.apps.first {
            $0.bundleID == app.bundleIdentifier || $0.bundleID.hasPrefix(app.bundleIdentifier + ".")
        }
    }

    /// Updates the user doesn't want, by bundle ID. A newer one is offered again.
    @Published private(set) var skipped = UserDefaults.standard.dictionary(forKey: "sources.skippedUpdates") as? [String: String] ?? [:]

    private static func build(_ version: SourceVersion) -> String { "\(version.version) \(version.buildVersion ?? "")" }

    func skipsUpdate(_ app: SourceApp) -> Bool {
        app.latest.map { skipped[app.bundleIdentifier] == Self.build($0) } ?? false
    }

    func skipUpdate(_ app: SourceApp, _ skip: Bool) {
        skipped[app.bundleIdentifier] = skip ? app.latest.map(Self.build) : nil
        UserDefaults.standard.set(skipped, forKey: "sources.skippedUpdates")
    }

    /// Sources whose updates don't send a notification.
    @Published private(set) var quietSources = Set(UserDefaults.standard.stringArray(forKey: "sources.quiet") ?? [])

    func setQuiet(_ url: URL, _ quiet: Bool) {
        if quiet { quietSources.insert(url.absoluteString) } else { quietSources.remove(url.absoluteString) }
        UserDefaults.standard.set(Array(quietSources), forKey: "sources.quiet")
    }

    func hasUpdate(_ app: SourceApp) -> Bool {
        guard let installed = installed(app), let latest = app.latest, skipped[app.bundleIdentifier] != Self.build(latest) else { return false }
        if Self.isNewer(latest.version, than: installed.version) { return true }
        // The same version can be built again. Only known for apps installed from a source.
        guard latest.version == installed.version, let mine = builds[installed.bundleID], mine.version == latest.version else { return false }
        func newer(_ theirs: String?, _ ours: String?) -> Bool {
            guard let theirs, let ours else { return false }
            return Self.isNewer(theirs, than: ours)
        }
        return newer(latest.buildVersion, mine.build) || newer(latest.marketingVersion, mine.marketing)
    }

    /// Which build of a version a download is, by file name, and which one is installed, by bundle ID.
    private struct Build: Codable { var version: String; var build: String?; var marketing: String? }

    private func readBuilds(_ key: String) -> [String: Build] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Build].self, from: $0) } ?? [:]
    }

    private static let downloadedKey = "sources.downloadedBuilds"
    private static let installedKey = "sources.installedBuilds"
    private lazy var builds: [String: Build] = readBuilds(Self.installedKey)

    private func noteDownload(_ version: SourceVersion, as file: URL) {
        var all = readBuilds(Self.downloadedKey)
        all[file.lastPathComponent] = Build(version: version.version, build: version.buildVersion, marketing: version.marketingVersion)
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.downloadedKey)
    }

    /// After an install, so a newer build of the same version counts as an update.
    func noteInstalled(_ app: InstalledApp) {
        builds[app.bundleID] = app.ipaFile.flatMap { readBuilds(Self.downloadedKey)[$0] }
        UserDefaults.standard.set(try? JSONEncoder().encode(builds), forKey: Self.installedKey)
    }

    /// The source app an installed app came from, if any source lists it.
    func sourceApp(for installed: InstalledApp) -> SourceApp? {
        sources.flatMap(\.apps).first {
            installed.bundleID == $0.bundleIdentifier || installed.bundleID.hasPrefix($0.bundleIdentifier + ".")
        }
    }

    var updates: [SourceApp] {
        sources.flatMap(\.apps).filter(hasUpdate)
    }

    // MARK: - Download

    /// Downloads a version's IPA into the cache, named so the install flow shows
    /// "Name version", and returns it for `InstallController.begin(.ipa(_:))`.
    func downloadIPA(_ app: SourceApp, _ version: SourceVersion) async throws -> URL {
        guard download == nil else { throw SourceError.busy }
        download = (app.id, 0)
        defer { download = nil }
        AppLog.shared.info(.install, "Downloading \(app.name) \(version.version) from its source")

        let appID = app.id
        let onProgress: @Sendable (Double) -> Void = { fraction in
            Task { @MainActor in
                if AppSources.shared.download?.appID == appID { AppSources.shared.download = (appID, fraction) }
            }
        }
        let (temp, response) = try await ResumableDownload.fetch(version.downloadURL, progress: onProgress)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SourceError.http(http.statusCode)
        }
        // A broken link often answers with a web page instead of the IPA.
        guard Self.looksLikeZip(temp) else {
            try? FileManager.default.removeItem(at: temp)
            throw SourceError.notAnIPA
        }

        let expected = version.sha256
        if let problem = await Task.detached(priority: .userInitiated, operation: { InstallReview.checksumProblem(temp, expected: expected) }).value {
            try? FileManager.default.removeItem(at: temp)
            throw SourceError.damaged(problem)
        }

        let base = Self.fileSafe(app.name)
        let destination = StoreCatalog.cacheDirectory.appendingPathComponent(Self.cacheName(app, version))
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
        noteDownload(version, as: destination)
        Self.mark(destination, asOurs: Self.sameSource(app.sourceURL, NewsFeed.ownSource))
        // Only the newest download of each app is kept.
        let old = (try? FileManager.default.contentsOfDirectory(at: StoreCatalog.cacheDirectory, includingPropertiesForKeys: nil)) ?? []
        let before = old.filter { Self.isAnotherVersion($0, of: base, than: destination) }
        if let changed = before.filter({ !Customization.load(for: $0).isEmpty }).max(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            Customization.carryOver(from: changed, to: destination)
        }
        for file in before {
            if !InstallController.shared.apps.contains(where: { $0.ipaFile == file.lastPathComponent }) {
                try? FileManager.default.removeItem(at: file)
                Customization.remove(for: file)
            }
        }
        return destination
    }

    /// Goes by the names: the folder's list can spell the same path in another way
    /// (/private/var), and then the new download itself was deleted (#71). What follows the
    /// name has to be a version, or "YouTube" would take "YouTube Music" along.
    nonisolated private static func isAnotherVersion(_ file: URL, of base: String, than new: URL) -> Bool {
        let name = file.lastPathComponent, prefix = "Imported-\(base) "
        guard file.pathExtension == "ipa", name != new.lastPathComponent, name.hasPrefix(prefix) else { return false }
        return name.dropFirst(prefix.count).first?.isNumber == true
    }

    nonisolated static func cacheName(_ app: SourceApp, _ version: SourceVersion) -> String {
        "Imported-\(fileSafe(app.name)) \(fileSafe(version.version)).ipa"
    }

    /// Downloads an IPA from a pasted link into the cache.
    func downloadIPA(from url: URL) async throws -> URL {
        guard download == nil else { throw SourceError.busy }
        download = (url.absoluteString, 0)
        defer { download = nil }
        AppLog.shared.info(.install, "Downloading an IPA from \(url.host ?? "a link")")
        let id = url.absoluteString
        let onProgress: @Sendable (Double) -> Void = { fraction in
            Task { @MainActor in
                if AppSources.shared.download?.appID == id { AppSources.shared.download = (id, fraction) }
            }
        }
        let (temp, response) = try await ResumableDownload.fetch(url, progress: onProgress)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SourceError.http(http.statusCode)
        }
        guard Self.looksLikeZip(temp) else {
            try? FileManager.default.removeItem(at: temp)
            throw SourceError.notAnIPA
        }
        let suggested = response.suggestedFilename ?? url.lastPathComponent
        let base = Self.fileSafe((suggested as NSString).deletingPathExtension)
        let destination = StoreCatalog.cacheDirectory.appendingPathComponent("Imported-\(base.isEmpty ? "App" : base).ipa")
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
        return destination
    }

    // MARK: - AltLoad's own source

    private nonisolated static let oursKey = "sources.ownIPAs"

    /// Apps from AltLoad's own source install like the stores do: with the Apple ID, as they
    /// are. Their IPAs are remembered by name, so a refresh does the same.
    nonisolated static func isOurs(_ ipa: URL) -> Bool {
        (UserDefaults.standard.stringArray(forKey: oursKey) ?? []).contains(ipa.lastPathComponent)
    }

    /// Odysseus also works with an enterprise certificate, unlike the others from AltLoad's source.
    nonisolated static func takesCertificate(_ ipa: URL) -> Bool {
        !isOurs(ipa) || ipa.lastPathComponent.hasPrefix("Imported-Odysseus ")
    }

    private nonisolated static func mark(_ ipa: URL, asOurs ours: Bool) {
        var names = Set(UserDefaults.standard.stringArray(forKey: oursKey) ?? [])
        if ours { names.insert(ipa.lastPathComponent) } else { names.remove(ipa.lastPathComponent) }
        UserDefaults.standard.set(Array(names), forKey: oursKey)
    }

    // MARK: - Helpers

    /// Accepts an https link, a link without a scheme, or an altstore:// / sidestore://
    /// "add source" link (`…://source?url=https://…`).
    nonisolated static func normalize(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["altstore", "sidestore", "altload"].contains(scheme) {
            guard let inner = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value else { return nil }
            text = inner
        }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else { return nil }
        return url
    }

    /// The same source with or without a trailing slash.
    nonisolated static func sameSource(_ a: URL, _ b: URL) -> Bool {
        func key(_ u: URL) -> String {
            var s = u.absoluteString.lowercased()
            while s.hasSuffix("/") { s.removeLast() }
            return s
        }
        return key(a) == key(b)
    }

    /// Version strings compared number by number; "1.2" and "1.2.0" are the same.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            var p = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            while p.last == 0 { p.removeLast() }
            return p
        }
        let x = parts(a), y = parts(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Asks a source that doesn't answer twice more.
    nonisolated private static func fetchAgain(_ url: URL) async throws -> AppSource {
        for wait in [1, 2] {
            do { return try await fetch(url) } catch is URLError { try await Task.sleep(for: .seconds(wait)) }
        }
        return try await fetch(url)
    }

    /// The last answer of a source, for when it can't be reached.
    nonisolated private static func copyFile(_ url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Sources/\(name).json")
    }

    nonisolated private static func savedCopy(of url: URL) -> (source: AppSource, date: Date)? {
        let file = copyFile(url)
        guard let data = try? Data(contentsOf: file), let source = try? parse(data, url: url) else { return nil }
        let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .now
        return (source, date)
    }

    nonisolated static func fetch(_ url: URL) async throws -> AppSource {
        // The container moves on every install, so only the name of a file counts.
        if url.isFileURL {
            let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("AltLoad/sources/\(url.lastPathComponent)")
            return try parse(Data(contentsOf: file), url: url)
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw SourceError.http(http.statusCode)
        }
        let source = try parse(data, url: url)
        let file = copyFile(url)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return source
    }

    nonisolated static func parse(_ data: Data, url: URL) throws -> AppSource {
        if let source = try? parseAltStore(data, url: url), !source.apps.isEmpty { return source }
        if let source = parseOtherFormats(data, url: url), !source.apps.isEmpty { return source }
        return try parseAltStore(data, url: url)
    }

    /// Repos in other common layouts: ESign-style lists, Scarlet-style category
    /// arrays under any key, or a bare array of apps. Any dictionary with a name
    /// and an IPA link counts as an app; field names vary, so several are tried.
    nonisolated static func parseOtherFormats(_ data: Data, url: URL) -> AppSource? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        func str(_ d: [String: Any], _ keys: [String]) -> String? {
            for k in keys { if let v = d[k] as? String, !v.isEmpty { return v } }
            return nil
        }
        func link(_ d: [String: Any], _ keys: [String]) -> URL? {
            str(d, keys).flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0.scheme == nil ? nil : $0 }
        }
        var found: [[String: Any]] = []
        func walk(_ any: Any, depth: Int) {
            guard depth < 4 else { return }
            if let list = any as? [Any] {
                for item in list { walk(item, depth: depth + 1) }
            } else if let d = any as? [String: Any] {
                if str(d, ["name", "title", "appName"]) != nil,
                   link(d, ["downloadURL", "down", "download", "ipa", "url", "link"]) != nil {
                    found.append(d)
                } else {
                    for value in d.values { walk(value, depth: depth + 1) }
                }
            }
        }
        walk(root, depth: 0)
        guard !found.isEmpty else { return nil }

        var byBundle: [String: (app: [String: Any], versions: [SourceVersion])] = [:]
        var order: [String] = []
        for d in found {
            guard let name = str(d, ["name", "title", "appName"]),
                  let download = link(d, ["downloadURL", "down", "download", "ipa", "url", "link"]) else { continue }
            let bundle = str(d, ["bundleIdentifier", "bundleID", "bundleId", "identifier", "bundle"])
                ?? "source." + name.lowercased().filter { $0.isLetter || $0.isNumber }
            let size = (d["size"] as? Int) ?? (d["size"] as? String).flatMap(Int.init)
            let version = SourceVersion(version: str(d, ["version", "appVersion"]) ?? "1.0",
                                        date: str(d, ["versionDate", "date", "updated"]), downloadURL: download, size: size,
                                        minOSVersion: str(d, ["minOSVersion", "minIOS"]),
                                        notes: str(d, ["versionDescription", "changelog"]))
            if byBundle[bundle] == nil { order.append(bundle); byBundle[bundle] = (d, []) }
            byBundle[bundle]?.versions.append(version)
        }
        let apps: [SourceApp] = order.compactMap { bundle in
            guard let entry = byBundle[bundle] else { return nil }
            let d = entry.app
            let versions = entry.versions.sorted { isNewer($0.version, than: $1.version) }
            return SourceApp(sourceURL: url, name: str(d, ["name", "title", "appName"]) ?? bundle, bundleIdentifier: bundle,
                             developer: str(d, ["developerName", "developer", "dev", "author"]),
                             subtitle: str(d, ["subtitle"]),
                             description: str(d, ["localizedDescription", "description", "appDescription"]),
                             iconURL: link(d, ["iconURL", "icon", "appIcon", "image"]), versions: versions)
        }
        let top = root as? [String: Any] ?? [:]
        let meta = top["META"] as? [String: Any] ?? [:]
        let name = str(top, ["name", "repoName", "title"]) ?? str(meta, ["repoName", "name"]) ?? url.host ?? url.absoluteString
        let icon = link(top, ["iconURL", "sourceicon", "icon", "repoIcon"]) ?? link(meta, ["repoIcon", "icon"])
        return AppSource(url: url, name: name, iconURL: icon, apps: apps)
    }

    nonisolated static func parseAltStore(_ data: Data, url: URL) throws -> AppSource {
        guard let raw = try? JSONDecoder().decode(RawSource.self, from: data) else { throw SourceError.notASource }
        let name = raw.name ?? url.host ?? url.absoluteString
        func web(_ text: String?) -> URL? {
            text.flatMap(URL.init(string:)).flatMap { ["https", "http"].contains($0.scheme?.lowercased()) ? $0 : nil }
        }
        let apps: [SourceApp] = raw.apps.compactMap { item in
            guard let app = item.value, let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { return nil }
            func read(_ list: [Lenient<RawVersion>]?) -> [SourceVersion] {
                (list ?? []).compactMap { item in
                    guard let v = item.value, let version = v.version, let link = v.downloadURL.flatMap(URL.init(string:)) else { return nil }
                    return SourceVersion(version: version, date: v.date, downloadURL: link, size: v.size?.value,
                                         minOSVersion: v.minOSVersion, notes: v.localizedDescription, sha256: v.sha256,
                                         buildVersion: v.buildVersion?.value?.text, marketingVersion: v.marketingVersion?.value?.text)
                }
            }
            var versions = read(app.versions)
            let betas = (app.releaseChannels ?? []).compactMap(\.value).filter { $0.track?.lowercased() != "stable" }.flatMap { read($0.releases) }
            // Older sources put the only version on the app itself.
            if versions.isEmpty, let version = app.version, let link = app.downloadURL.flatMap(URL.init(string:)) {
                versions = [SourceVersion(version: version, date: app.versionDate, downloadURL: link, size: app.size?.value,
                                          minOSVersion: nil, notes: app.versionDescription)]
            }
            guard !versions.isEmpty else { return nil }
            return SourceApp(sourceURL: url, name: app.name ?? bundleID, bundleIdentifier: bundleID,
                             developer: app.developerName, subtitle: app.subtitle,
                             description: app.localizedDescription,
                             iconURL: app.iconURL.flatMap(URL.init(string:)), versions: versions,
                             screenshots: (app.screenshots?.value?.links ?? app.screenshotURLs?.value?.links ?? []).compactMap(web),
                             permissions: app.appPermissions?.value?.declared, betas: betas)
        }
        let news: [SourceNews] = (raw.news ?? []).compactMap(\.value).compactMap { item in
            guard let title = item.title, !title.isEmpty else { return nil }
            return SourceNews(sourceURL: url, sourceName: name, identifier: item.identifier ?? title, title: title,
                              caption: item.caption, date: SourceNews.date(from: item.date), tintColor: item.tintColor,
                              imageURL: web(item.imageURL), link: web(item.url), appID: item.appID)
        }
        return AppSource(url: url, name: name, iconURL: raw.iconURL.flatMap(URL.init(string:)), apps: apps, news: news)
    }

    private nonisolated static func looksLikeZip(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 2)) == Data("PK".utf8)
    }

    private nonisolated static func fileSafe(_ s: String) -> String {
        String(s.map { "/:\\?%*|\"<>".contains($0) ? "-" : $0 }).trimmingCharacters(in: .whitespaces)
    }

    // Lenient decoding: one malformed app or version doesn't hide the rest.
    private struct RawSource: Decodable {
        let name: String?
        let iconURL: String?
        let apps: [Lenient<RawApp>]
        let news: [Lenient<RawNews>]?
    }

    private struct RawNews: Decodable {
        let title: String?
        let identifier: String?
        let caption: String?
        let date: String?
        let tintColor: String?
        let imageURL: String?
        let url: String?
        let appID: String?
    }

    private struct RawApp: Decodable {
        let name: String?
        let bundleIdentifier: String?
        let developerName: String?
        let subtitle: String?
        let localizedDescription: String?
        let iconURL: String?
        let versions: [Lenient<RawVersion>]?
        let releaseChannels: [Lenient<RawChannel>]?
        let version: String?
        let versionDate: String?
        let versionDescription: String?
        let downloadURL: String?
        let size: Lenient<Int>?
        let screenshots: Lenient<RawScreenshots>?
        let screenshotURLs: Lenient<RawScreenshots>?
        let appPermissions: Lenient<RawPermissions>?
    }

    /// Links, or {"imageURL"} objects, or those under "iphone" and "ipad".
    private struct RawScreenshots: Decodable {
        private struct Shot: Decodable {
            let link: String?
            init(from decoder: Decoder) throws {
                struct Object: Decodable { let imageURL: String? }
                link = (try? decoder.singleValueContainer().decode(String.self)) ?? (try? Object(from: decoder))?.imageURL
            }
        }

        let links: [String]
        init(from decoder: Decoder) throws {
            if let list = try? [Shot](from: decoder) {
                links = list.compactMap(\.link)
            } else {
                let byDevice = try [String: [Shot]](from: decoder)
                links = (byDevice["iphone"] ?? byDevice["ipad"] ?? []).compactMap(\.link)
            }
        }
    }

    /// Entitlements as names or {"name"}; privacy as {"Camera": "why"} or [{"name", "usageDescription"}].
    private struct RawPermissions: Decodable {
        private struct Named: Decodable {
            let name: String
            var why: String?
            private struct Object: Decodable { let name: String; let usageDescription: String? }
            init(from decoder: Decoder) throws {
                if let word = try? decoder.singleValueContainer().decode(String.self) { name = word } else {
                    let object = try Object(from: decoder)
                    name = object.name
                    why = object.usageDescription
                }
            }
        }

        let declared: DeclaredPermissions
        private enum CodingKeys: String, CodingKey { case entitlements, privacy }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            var found = DeclaredPermissions()
            found.entitlements = ((try? values.decode([Named].self, forKey: .entitlements)) ?? []).map(\.name)
            if let words = try? values.decode([String: String].self, forKey: .privacy) {
                found.privacy = words
            } else {
                for item in (try? values.decode([Named].self, forKey: .privacy)) ?? [] { found.privacy[item.name] = item.why ?? "" }
            }
            declared = found
        }
    }

    private struct RawChannel: Decodable {
        let track: String?
        let releases: [Lenient<RawVersion>]?
    }

    /// A build number, written as text or as a number.
    private struct Word: Decodable {
        let text: String
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            text = try (try? value.decode(String.self)) ?? String(value.decode(Int.self))
        }
    }

    private struct RawVersion: Decodable {
        let buildVersion: Lenient<Word>?
        let marketingVersion: Lenient<Word>?
        let version: String?
        let date: String?
        let downloadURL: String?
        let size: Lenient<Int>?
        let minOSVersion: String?
        let localizedDescription: String?
        let sha256: String?
    }

    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    enum SourceError: LocalizedError {
        case badLink, alreadyAdded, notASource, http(Int), notAnIPA, busy, damaged(String)

        var errorDescription: String? {
            switch self {
            case .badLink: String(localized: "That isn't a source link. Paste an https link, or an altstore:// or sidestore:// source link.")
            case .alreadyAdded: String(localized: "That source is already added.")
            case .notASource: String(localized: "That link doesn't lead to a source AltLoad can read.")
            case .http(let code): String(localized: "The source returned HTTP \(code).")
            case .notAnIPA: String(localized: "The download wasn't an IPA. The source's link may be broken.")
            case .busy: String(localized: "Another download is running.")
            case .damaged(let why): why
            }
        }
    }
}
