import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// .ipa, declared in Info.plist so Files lets it be picked.
    static let ipa = UTType(importedAs: "com.apple.itunes.ipa", conformingTo: .zip)
    /// .mobiledevicepairing, declared in Info.plist too.
    static let pairingFile = UTType(importedAs: "com.mirazbakis.altload.mobiledevicepairing", conformingTo: .propertyList)

    static let ipaFiles: [UTType] = [
        .ipa, UTType(filenameExtension: "ipa"), UTType(filenameExtension: "ipa", conformingTo: .data),
    ].compactMap { $0 } + [.zip, .data]

    /// Backups, pairing files and plists: names every way iOS might see them so none are greyed out.
    /// Entitlements have no system type, so theirs comes with the property list's.
    static let entitlementFiles: [UTType] = [
        UTType(filenameExtension: "entitlements"), UTType(filenameExtension: "entitlements", conformingTo: .data),
    ].compactMap { $0 } + plistFiles

    static let plistFiles: [UTType] = [
        .propertyList, .xml, .pairingFile,
        UTType(filenameExtension: "plist"), UTType(filenameExtension: "plist", conformingTo: .data),
        UTType(filenameExtension: "mobiledevicepairing"), UTType(filenameExtension: "mobiledevicepairing", conformingTo: .data),
    ].compactMap { $0 } + [.data, .item]
}

/// The stores AltLoad installs. AltStore is the default.
enum StoreApp: String, CaseIterable, Identifiable, Codable {
    case altstore
    case altstoreBeta
    case sidestore
    case sidestoreNightly
    case sidestoreLC
    case sidestoreLCNightly
    case husk
    case utm
    case melonx
    case madeira
    /// AltLoad itself, signed with the user's own Apple ID.
    case altload

    var id: String { rawValue }

    static let stores: [StoreApp] = [.altstore, .altstoreBeta, .sidestore, .sidestoreNightly, .sidestoreLC, .sidestoreLCNightly, .altload]
    static let emulators: [StoreApp] = [.husk, .utm, .melonx, .madeira]

    /// Name under a grid icon.
    var shortName: String {
        switch self {
        case .altstoreBeta: "AltStore Beta"
        case .sidestoreNightly: "SideStore Nightly"
        case .sidestoreLC: "SideStore + LC"
        case .sidestoreLCNightly: "SideStore LC Nightly"
        default: name
        }
    }

    static let defaultsKey = "store.selected"

    /// The store picked on the Install tab. AltStore unless the user changed it.
    static var selected: StoreApp {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(StoreApp.init(rawValue:)) ?? .altstore }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    var name: String {
        switch self {
        case .altstore: "AltStore"
        case .altstoreBeta: "AltStore Beta"
        case .sidestore: "SideStore"
        case .sidestoreNightly: "SideStore Nightly"
        case .sidestoreLC: "SideStore + LC"
        case .sidestoreLCNightly: "SideStore + LC Nightly"
        case .husk: "Husk"
        case .utm: "UTM"
        case .melonx: "MeloNX"
        case .madeira: "Madeira"
        case .altload: "AltLoad"
        }
    }

    /// Short label under the name on the Install tab.
    var channel: String {
        switch self {
        case .altstore: String(localized: "Classic")
        case .altstoreBeta: String(localized: "Beta")
        case .sidestore: String(localized: "Standalone")
        case .sidestoreLC: String(localized: "LiveContainer")
        case .sidestoreNightly: String(localized: "Nightly")
        case .sidestoreLCNightly: String(localized: "LC Nightly")
        case .husk: String(localized: "Android")
        case .utm: String(localized: "Virtual machines")
        case .melonx: String(localized: "Switch")
        case .madeira: String(localized: "Windows games")
        case .altload: String(localized: "This app")
        }
    }

    var tagline: String {
        switch self {
        case .altstore: String(localized: "The original alternative app store")
        case .altstoreBeta: String(localized: "Early builds of AltStore's next version")
        case .sidestore: String(localized: "Refreshes apps itself, no AltServer needed")
        case .sidestoreLC: String(localized: "SideStore inside LiveContainer: run apps without installing them")
        case .sidestoreNightly: String(localized: "Newest SideStore build from main")
        case .sidestoreLCNightly: String(localized: "Newest LiveContainer + SideStore build")
        case .husk: String(localized: "Android apps and games on your iPhone")
        case .utm: String(localized: "Run Windows, Linux and more in virtual machines")
        case .melonx: String(localized: "Nintendo Switch emulator")
        case .madeira: String(localized: "Windows PC games on your iPhone")
        case .altload: String(localized: "AltLoad itself, signed with your own Apple ID")
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .altstore: "com.rileytestut.AltStore"
        case .altstoreBeta: "com.rileytestut.AltStore.Beta"
        case .sidestore, .sidestoreNightly: "com.SideStore.SideStore"
        case .sidestoreLC, .sidestoreLCNightly: "com.kdt.livecontainer"
        case .husk: "com.husk.app"
        case .utm: "com.utmapp.UTM"
        case .melonx: "com.stossy11.MeloNX"
        case .madeira: "com.madeira.emulator"
        case .altload: "com.mirazbakis.altload"
        }
    }

    var isSideStore: Bool {
        switch self {
        case .sidestore, .sidestoreNightly, .sidestoreLC, .sidestoreLCNightly: true
        default: false
        }
    }

    /// Has its own Apple sign-in, which AltLoad can fill in.
    var takesSignIn: Bool { isSideStore || self == .altstore || self == .altstoreBeta || self == .altload }

    /// Emulators that only run with a debugger's help. AltLoad offers to open them with JIT.
    var needsJIT: Bool { self == .utm || self == .melonx }

    /// Has its own JIT helper, which reads a pairing file from Documents/StikJIT.
    var hasBuiltInJIT: Bool { self == .husk || self == .madeira }

    /// The release feed of an app that publishes no AltStore source.
    var releaseFeed: StoreFeed? {
        switch self {
        case .utm: .github(repo: "utmapp/UTM", asset: "UTM.ipa")
        case .melonx: .releases(api: defaultSourceURL, prefix: "MeloNX")
        // Its IPA carries the version in its name.
        case .madeira: .releases(api: defaultSourceURL, prefix: "Madeira")
        case .altload: .github(repo: "mirazbakis/AltLoad", asset: "AltLoad.ipa")
        default: nil
        }
    }

    /// Nightlies install over the regular build (same bundle ID), so they share
    /// its record and on-device check.
    var isNightly: Bool { self == .sidestoreNightly || self == .sidestoreLCNightly }

    /// The regular store a nightly belongs to; itself otherwise.
    var base: StoreApp {
        switch self {
        case .sidestoreNightly: .sidestore
        case .sidestoreLCNightly: .sidestoreLC
        default: self
        }
    }

    /// The AltStore-format source AltLoad reads first. Settings can override it.
    var defaultSourceURL: URL {
        switch self {
        case .altstore, .altstoreBeta: URL(string: "https://apps.altstore.io")!
        case .sidestore: URL(string: "https://apps.sidestore.io")!
        // LiveContainer has no source of its own; its GitHub releases are the feed.
        case .sidestoreLC: URL(string: "https://api.github.com/repos/LiveContainer/LiveContainer/releases/latest")!
        // Both projects publish nightlies as a GitHub release tagged "nightly".
        case .sidestoreNightly: URL(string: "https://api.github.com/repos/SideStore/SideStore/releases/tags/nightly")!
        case .sidestoreLCNightly: URL(string: "https://api.github.com/repos/LiveContainer/LiveContainer/releases/tags/nightly")!
        case .husk: URL(string: "https://raw.githubusercontent.com/Leviidev/Husk/main/altsource.json")!
        // No sources of their own; the release listings are the feed.
        case .utm: URL(string: "https://api.github.com/repos/utmapp/UTM/releases/latest")!
        case .melonx: URL(string: "https://starforgejo.dev/api/v1/repos/projects/MeloNX/releases/latest")!
        case .madeira: URL(string: "https://api.github.com/repos/willfaust/Madeira/releases/latest")!
        case .altload: URL(string: "https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json")!
        }
    }

    /// Where else to look when the source is down, tried in order. SideStore's
    /// repository and source go offline now and then, so it has a mirror, its GitHub
    /// releases and a known-good build to fall back on.
    var fallbackFeeds: [StoreFeed] {
        switch self {
        // Their pages move now and then. The file host has the same source, and the
        // pinned builds are on it too.
        case .altstore:
            [
                .source(URL(string: "https://cdn.altstore.io/file/altstore/apps.json")!),
                .pinned(version: "2.3.4", url: URL(string: "https://cdn.altstore.io/file/altstore/apps/altstore/2_3_4.ipa")!)
            ]
        case .altstoreBeta:
            [
                .source(URL(string: "https://cdn.altstore.io/file/altstore/apps.json")!),
                .pinned(version: "2.3.4b", url: URL(string: "https://cdn.altstore.io/file/altstore/apps/altstore/2_3_4_b.ipa")!)
            ]
        case .sidestore:
            [
                .source(URL(string: "https://sidestore.io/apps.json")!),
                .github(repo: "SideStore/SideStore", asset: "SideStore.ipa"),
                .pinned(version: "0.6.2", url: URL(string: "https://github.com/SideStore/SideStore/releases/download/0.6.2/SideStore.ipa")!)
            ]
        case .sidestoreLC:
            [
                .pinned(version: "3.8.0", url: URL(string: "https://github.com/LiveContainer/LiveContainer/releases/download/3.8.0/LiveContainer%2BSideStore.ipa")!)
            ]
        case .sidestoreNightly:
            [.pinned(version: "Nightly", url: URL(string: "https://github.com/SideStore/SideStore/releases/download/nightly/SideStore.ipa")!)]
        case .sidestoreLCNightly:
            [.pinned(version: "Nightly", url: URL(string: "https://github.com/LiveContainer/LiveContainer/releases/download/nightly/LiveContainer%2BSideStore.ipa")!)]
        case .husk:
            [
                .github(repo: "Leviidev/Husk", asset: "Husk.ipa"),
                .pinned(version: "3.3", url: URL(string: "https://github.com/Leviidev/Husk/releases/download/3.3/Husk.ipa")!)
            ]
        case .utm:
            [.pinned(version: "5.0.8", url: URL(string: "https://github.com/utmapp/UTM/releases/download/v5.0.8/UTM.ipa")!)]
        case .melonx:
            [.pinned(version: "2.7", url: URL(string: "https://starforgejo.dev/projects/MeloNX/releases/download/2.7/MeloNX.ipa")!)]
        case .madeira:
            [.pinned(version: "0.2.0", url: URL(string: "https://github.com/willfaust/Madeira/releases/download/v0.2.0/Madeira-0.2.0.ipa")!)]
        case .altload:
            [.source(URL(string: "https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json")!)]
        }
    }

    /// Shown until the source's icon loads.
    var fallbackSymbol: String {
        switch self {
        case .altstore: "square.stack.3d.up.fill"
        case .altstoreBeta: "testtube.2"
        case .sidestore: "arrow.triangle.2.circlepath"
        case .sidestoreLC: "shippingbox.fill"
        case .sidestoreNightly, .sidestoreLCNightly: "moon.stars.fill"
        case .husk, .melonx: "gamecontroller.fill"
        case .utm: "desktopcomputer"
        case .madeira: "pc"
        case .altload: "arrow.down.app.fill"
        }
    }

    /// Icon used when the feed doesn't name one (GitHub releases).
    var defaultIconURL: URL? {
        switch self {
        case .altstore, .altstoreBeta: nil
        case .utm: URL(string: "https://raw.githubusercontent.com/utmapp/UTM/main/Platform/Assets.xcassets/AppIcon.appiconset/Icon.png")!
        case .sidestoreLC, .sidestoreLCNightly: URL(string: "https://raw.githubusercontent.com/LiveContainer/LiveContainer/main/screenshots/AppIcon1024.png")!
        // Its web pages answer apps with HTML, so the icon comes from the API.
        case .melonx: URL(string: "https://starforgejo.dev/api/v1/repos/projects/MeloNX/raw/src/MeloNX/MeloNX/Assets/Assets.xcassets/AppIcon.appiconset/nxgradientpng.png?ref=master")!
        case .madeira: URL(string: "https://raw.githubusercontent.com/willfaust/Madeira/HEAD/app/Madeira/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png")
        case .altload: URL(string: "https://raw.githubusercontent.com/mirazbakis/AltLoad/main/docs/assets/logo.png")
        case .husk: URL(string: "https://raw.githubusercontent.com/Leviidev/Husk/main/src/app/Husk/Assets.xcassets/AppIcon.appiconset/Icon-Default.png")
        default: URL(string: "https://apps.sidestore.io/apps/sidestore/v0.1.1/icon.png")
        }
    }

    /// URL scheme the store registers, to see whether it's on this iPhone.
    var queryScheme: String {
        switch self {
        case .altstore, .altstoreBeta: "altstore-\(bundleIdentifier)"
        case .sidestore, .sidestoreNightly: "sidestore"
        case .sidestoreLC, .sidestoreLCNightly: "livecontainer"
        case .husk: "husk"
        case .utm: "UTM"
        case .melonx: "melonx"
        case .madeira: "madeira"
        case .altload: "altload"
        }
    }

    var sourceDefaultsKey: String { "\(rawValue).sourceURL" }

    /// File-name prefix for cached IPAs. AltStore's are kept as before so old caches are found.
    var cacheName: String {
        switch self {
        case .sidestoreLC: "LiveContainer+SideStore"
        case .sidestoreLCNightly: "LiveContainer+SideStore Nightly"
        default: name
        }
    }

    func sourceURL() -> URL {
        if let s = UserDefaults.standard.string(forKey: sourceDefaultsKey),
           let url = URL(string: s), url.scheme == "https" {
            return url
        }
        return defaultSourceURL
    }

    /// The store an installed bundle ID belongs to. Signing appends the team ID
    /// (com.rileytestut.AltStore.ABCDE12345), so match on the prefix, longest
    /// identifier first so AltStore Beta isn't taken for AltStore.
    static func matching(bundleID: String) -> StoreApp? {
        allCases
            .filter { !$0.isNightly }
            .sorted { $0.bundleIdentifier.count > $1.bundleIdentifier.count }
            .first { bundleID == $0.bundleIdentifier || bundleID.hasPrefix($0.bundleIdentifier + ".") }
    }
}

/// Somewhere a store's newest build can be found.
enum StoreFeed {
    /// An AltStore-format source (apps.json).
    case source(URL)
    /// The latest GitHub release of `repo`, using the asset called `asset`.
    case github(repo: String, asset: String)
    /// A GitHub release by tag (the nightlies), using the asset called `asset`.
    /// Its version is the date the asset was last rebuilt.
    case githubTag(repo: String, tag: String, asset: String)
    /// The latest release from a GitHub-style API at `api` (GitHub, or a Forgejo
    /// host), using the .ipa whose name starts with `prefix`.
    case releases(api: URL, prefix: String)
    /// A fixed build, last resort when everything else is offline.
    case pinned(version: String, url: URL)
}

/// A release of a store app, as listed in an AltStore-format source.
struct StoreRelease: Codable, Hashable {
    let version: String
    let buildVersion: String?
    let date: String?
    let downloadURL: URL
    let size: Int?
    let minOSVersion: String?
    let notes: String?
    let iconURL: URL?
}

/// Reads the newest release from each store's source and caches IPAs in
/// Application Support so refreshes work offline.
enum StoreCatalog {
    private struct Source: Decodable {
        let apps: [App]
    }

    private struct App: Decodable {
        let bundleIdentifier: String
        let iconURL: URL?
        let versions: [Version]?
        // Older sources put the newest version on the app itself.
        let version: String?
        let versionDate: String?
        let downloadURL: URL?
        let size: Int?
        let versionDescription: String?
    }

    private struct Version: Decodable {
        let version: String
        let buildVersion: String?
        let date: String?
        let downloadURL: URL
        let size: Int?
        let minOSVersion: String?
        let localizedDescription: String?
    }

    /// Newest release of `store`: its configured source first, then its fallbacks.
    static func latest(_ store: StoreApp) async throws -> StoreRelease {
        let primary = primaryFeed(store)
        var firstError: Error?
        for feed in [primary] + store.fallbackFeeds {
            // What was listed last time is better than a build fixed into AltLoad.
            if case .pinned = feed, let last = lastSeen(store) { return last }
            do {
                let found = try await release(of: store, from: feed)
                if case .pinned = feed {} else { remember(found, for: store) }
                return found
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if store.isSideStore, firstError != nil { throw CatalogError.repositoryDown(store) }
        throw firstError ?? CatalogError.notListed(store)
    }

    private static func seenKey(_ store: StoreApp) -> String { "catalog.lastSeen.\(store.rawValue)" }

    /// The newest release any feed listed, for when none answers. Only for the source
    /// it came from, so changing the source in Settings doesn't bring an old one back.
    private static func lastSeen(_ store: StoreApp) -> StoreRelease? {
        guard let data = UserDefaults.standard.data(forKey: seenKey(store)),
              let seen = try? JSONDecoder().decode([String: StoreRelease].self, from: data) else { return nil }
        return seen[store.sourceURL().absoluteString]
    }

    private static func remember(_ release: StoreRelease, for store: StoreApp) {
        let seen = [store.sourceURL().absoluteString: release]
        UserDefaults.standard.set(try? JSONEncoder().encode(seen), forKey: seenKey(store))
    }

    /// Downloads `release`, or the same app from somewhere else when its file doesn't
    /// arrive. `exactly` keeps to that version, for one the user picked.
    static func download(_ store: StoreApp, _ release: StoreRelease, exactly: Bool,
                         progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        do {
            return try await download(store, release, progress: progress)
        } catch {
            if Task.isCancelled { throw error }
            AppLog.shared.error(.install, "\(store.name) \(release.version) didn't download from \(release.downloadURL.host() ?? "?"): \(error.localizedDescription)")
            var tried: Set<URL> = [release.downloadURL]
            for feed in [primaryFeed(store)] + store.fallbackFeeds {
                guard let other = try? await self.release(of: store, from: feed), tried.insert(other.downloadURL).inserted,
                      !exactly || other.version == release.version else { continue }
                if let ipa = try? await download(store, other, progress: progress) {
                    AppLog.shared.info(.install, "Using \(store.name) \(other.version) from \(other.downloadURL.host() ?? "?") instead")
                    return ipa
                }
            }
            throw error
        }
    }

    private static func primaryFeed(_ store: StoreApp) -> StoreFeed {
        switch store {
        case .sidestoreNightly where store.sourceURL() == store.defaultSourceURL:
            return .githubTag(repo: "SideStore/SideStore", tag: "nightly", asset: "SideStore.ipa")
        case .sidestoreLCNightly where store.sourceURL() == store.defaultSourceURL:
            return .githubTag(repo: "LiveContainer/LiveContainer", tag: "nightly", asset: "LiveContainer+SideStore.ipa")
        case .sidestoreLC where store.sourceURL() == store.defaultSourceURL:
            return .github(repo: "LiveContainer/LiveContainer", asset: "LiveContainer+SideStore.ipa")
        default:
            if let feed = store.releaseFeed, store.sourceURL() == store.defaultSourceURL {
                return feed
            } else {
                return .source(store.sourceURL())
            }
        }
    }

    /// Every build of `store` that runs on this iOS version, newest first. Nightlies
    /// only publish their latest build, so they have none to choose from.
    static func versions(_ store: StoreApp) async -> [StoreRelease] {
        guard !store.isNightly else { return [] }
        var best: [StoreRelease] = []
        for feed in [primaryFeed(store)] + store.fallbackFeeds {
            let found = (try? await releases(of: store, from: feed)) ?? []
            if found.count > best.count { best = found }
            // A source listing a single build may still have older ones on GitHub.
            if best.count > 1 { break }
        }
        // The IPA cache goes by version, so each version is offered once.
        var seen = Set<String>()
        return best.filter { runsHere($0) && seen.insert($0.version).inserted }
    }

    private static func runsHere(_ release: StoreRelease) -> Bool {
        guard let minimum = release.minOSVersion else { return true }
        let parts = minimum.split(separator: ".").map { Int($0) ?? 0 }
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(
            majorVersion: parts.first ?? 0,
            minorVersion: parts.count > 1 ? parts[1] : 0,
            patchVersion: parts.count > 2 ? parts[2] : 0))
    }

    private static func releases(of store: StoreApp, from feed: StoreFeed) async throws -> [StoreRelease] {
        switch feed {
        case .source(let url):
            let source = try JSONDecoder().decode(Source.self, from: try await fetch(url, store))
            guard let app = source.apps.first(where: { $0.bundleIdentifier == store.bundleIdentifier }) else { return [] }
            return (app.versions ?? []).map { v in
                StoreRelease(
                    version: v.version, buildVersion: v.buildVersion, date: v.date,
                    downloadURL: v.downloadURL, size: v.size, minOSVersion: v.minOSVersion,
                    notes: v.localizedDescription, iconURL: app.iconURL ?? store.defaultIconURL)
            }
        case .github(let repo, let name):
            return try await listed(URL(string: "https://api.github.com/repos/\(repo)/releases")!, store) { $0 == name }
        case .releases(let api, let prefix):
            return try await listed(api.deletingLastPathComponent(), store) { $0.hasPrefix(prefix) && $0.hasSuffix(".ipa") }
        case .githubTag, .pinned:
            return []
        }
    }

    /// The stable releases at a GitHub-style listing that carry a matching IPA.
    private static func listed(_ api: URL, _ store: StoreApp, asset matches: (String) -> Bool) async throws -> [StoreRelease] {
        // GitHub and Forgejo name the page size differently and ignore the other's.
        let page = api.appending(queryItems: [.init(name: "per_page", value: "30"), .init(name: "limit", value: "30")])
        let found = try JSONDecoder().decode([GitHubRelease].self, from: try await fetch(page, store))
        return found.compactMap { release in
            guard release.draft != true, release.prerelease != true,
                  let asset = release.assets.first(where: { matches($0.name) }) else { return nil }
            return StoreRelease(
                version: release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "v")),
                buildVersion: nil, date: release.publishedAt,
                downloadURL: asset.browserDownloadURL, size: asset.size, minOSVersion: nil,
                notes: release.body, iconURL: store.defaultIconURL)
        }
    }

    private static func release(of store: StoreApp, from feed: StoreFeed) async throws -> StoreRelease {
        switch feed {
        case .source(let url):
            let data = try await fetch(url, store)
            let source = try JSONDecoder().decode(Source.self, from: data)
            guard let app = source.apps.first(where: { $0.bundleIdentifier == store.bundleIdentifier }) else {
                throw CatalogError.notListed(store)
            }
            if let v = app.versions?.first {
                return StoreRelease(
                    version: v.version, buildVersion: v.buildVersion, date: v.date,
                    downloadURL: v.downloadURL, size: v.size, minOSVersion: v.minOSVersion,
                    notes: v.localizedDescription, iconURL: app.iconURL ?? store.defaultIconURL)
            }
            if let version = app.version, let url = app.downloadURL {
                return StoreRelease(
                    version: version, buildVersion: nil, date: app.versionDate,
                    downloadURL: url, size: app.size, minOSVersion: nil,
                    notes: app.versionDescription, iconURL: app.iconURL ?? store.defaultIconURL)
            }
            throw CatalogError.notListed(store)

        case .github(let repo, let assetName):
            let data = try await fetch(URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!, store)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard let asset = release.assets.first(where: { $0.name == assetName }) else {
                throw CatalogError.notListed(store)
            }
            return StoreRelease(
                version: release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "v")),
                buildVersion: nil, date: release.publishedAt,
                downloadURL: asset.browserDownloadURL, size: asset.size, minOSVersion: nil,
                notes: release.body, iconURL: store.defaultIconURL)

        case .releases(let api, let prefix):
            let data = try await fetch(api, store)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard let asset = release.assets.first(where: { $0.name.hasPrefix(prefix) && $0.name.hasSuffix(".ipa") }) else {
                throw CatalogError.notListed(store)
            }
            return StoreRelease(
                version: release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "v")),
                buildVersion: nil, date: release.publishedAt,
                downloadURL: asset.browserDownloadURL, size: asset.size, minOSVersion: nil,
                notes: release.body, iconURL: store.defaultIconURL)

        case .githubTag(let repo, let tag, let assetName):
            let data = try await fetch(URL(string: "https://api.github.com/repos/\(repo)/releases/tags/\(tag)")!, store)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard let asset = release.assets.first(where: { $0.name == assetName }) else {
                throw CatalogError.notListed(store)
            }
            let built = asset.updatedAt ?? release.publishedAt
            return StoreRelease(
                version: "Nightly " + String((built ?? "").prefix(10)),
                buildVersion: nil, date: built,
                downloadURL: asset.browserDownloadURL, size: asset.size, minOSVersion: nil,
                notes: release.body, iconURL: store.defaultIconURL)

        case .pinned(let version, let url):
            // Only offer it if the file is actually there.
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.httpMethod = "HEAD"
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<400).contains(http.statusCode) {
                throw CatalogError.http(store, http.statusCode)
            }
            return StoreRelease(
                version: version, buildVersion: nil, date: nil, downloadURL: url, size: nil,
                minOSVersion: nil, notes: nil, iconURL: store.defaultIconURL)
        }
    }

    private static func fetch(_ url: URL, _ store: StoreApp) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CatalogError.http(store, http.statusCode)
        }
        return data
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let size: Int?
            let browserDownloadURL: URL
            let updatedAt: String?
            enum CodingKeys: String, CodingKey {
                case name, size
                case browserDownloadURL = "browser_download_url"
                case updatedAt = "updated_at"
            }
        }
        let tagName: String
        let publishedAt: String?
        let body: String?
        let assets: [Asset]
        let draft: Bool?
        let prerelease: Bool?
        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case publishedAt = "published_at"
            case body, assets, draft, prerelease
        }
    }

    // MARK: - IPA cache

    /// Kept as "AltStore" so IPAs cached by earlier versions are still found.
    static var cacheDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltStore", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func fileName(_ store: StoreApp, version: String) -> String {
        // Release builds carry "+" or "/" now and then; keep the name file-safe.
        let safe = version.replacingOccurrences(of: "/", with: "-")
        return "\(store.cacheName)-\(safe).ipa"
    }

    /// For a release built again under the same version.
    static func forget(_ store: StoreApp) {
        for file in (try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "ipa" && file.lastPathComponent.hasPrefix(store.cacheName + "-") {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func cachedIPA(_ store: StoreApp, version: String) -> URL? {
        let url = cacheDirectory.appendingPathComponent(fileName(store, version: version))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Most recent IPA of `store` on disk, used to refresh when offline.
    static func newestCachedIPA(_ store: StoreApp) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.pathExtension == "ipa" && $0.lastPathComponent.hasPrefix(store.cacheName + "-") }
            .max { a, b in modified(a) < modified(b) }
    }

    static func download(_ store: StoreApp, _ release: StoreRelease, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        if let cached = cachedIPA(store, version: release.version) { return cached }
        let (temp, response) = try await ResumableDownload.fetch(release.downloadURL, progress: progress)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CatalogError.http(store, http.statusCode)
        }
        // A sign-in or error page saved as an IPA would be reused until the next version.
        guard let file = try? FileHandle(forReadingFrom: temp), (try? file.read(upToCount: 2)) == Data("PK".utf8) else {
            throw CatalogError.notAnIPA
        }
        let destination = cacheDirectory.appendingPathComponent(fileName(store, version: release.version))
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
        pruneOldIPAs(of: store, keeping: destination)
        return destination
    }

    /// Keeps the newest two IPAs per store so the cache doesn't grow forever.
    private static func pruneOldIPAs(of store: StoreApp, keeping: URL) {
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "ipa" && $0.lastPathComponent.hasPrefix(store.cacheName + "-") }
            .sorted { modified($0) > modified($1) }
        for old in files.dropFirst(2) where old.lastPathComponent != keeping.lastPathComponent {
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// Copies an IPA picked in Files into the cache so it can be re-signed later.
    static func importIPA(from url: URL) throws -> URL {
        guard url.pathExtension.lowercased() == "ipa" else { throw CatalogError.notAnIPA }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let destination = cacheDirectory.appendingPathComponent("Imported-\(url.lastPathComponent)")
        try? FileManager.default.removeItem(at: destination)
        // Coordinate the read so a file still downloading from iCloud Drive arrives whole.
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            // The picker's copy is only for AltLoad, so it needn't be on the iPhone twice.
            let isOurs = readable.path.hasPrefix(FileManager.default.temporaryDirectory.path)
            do {
                if isOurs { try FileManager.default.moveItem(at: readable, to: destination) }
                else { try FileManager.default.copyItem(at: readable, to: destination) }
            } catch { copyError = error }
        }
        if let error = coordinationError ?? copyError { throw error }
        return destination
    }

    private static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    enum CatalogError: LocalizedError {
        case http(StoreApp, Int)
        case notListed(StoreApp)
        case notAnIPA
        case repositoryDown(StoreApp)

        var errorDescription: String? {
            switch self {
            case .repositoryDown(let store):
                String(localized: "\(store.name)'s repository is down right now and AltLoad has no copy saved. Try again later, or download the IPA elsewhere and pick it with Install IPA from Files.")
            case .notAnIPA: String(localized: "That file isn't an .ipa.")
            case .http(let store, let code): String(localized: "The \(store.name) source returned HTTP \(code).")
            case .notListed(let store): String(localized: "\(store.name) isn't listed in the configured source.")
            }
        }
    }
}
