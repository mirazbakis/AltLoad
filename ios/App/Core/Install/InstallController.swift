import AltLoadFFI
import Foundation
import UIKit
import UserNotifications
import WidgetKit

/// Where to reach this iPhone's RemotePairing service (via the loopback VPN).
struct SelfEndpoint: Sendable {
    let host: String
    let port: Int
    /// From the Bonjour advertisement, so the core can tell which one is this iPhone.
    var identifier: String? = nil
    var authTag: String? = nil
}

/// What an install flow signs and installs: a store's newest release, or an IPA the user picked.
enum InstallTarget: Identifiable, Equatable {
    case store(StoreApp)
    /// An IPA from Files, already copied into the cache.
    case ipa(URL)

    var id: String {
        switch self {
        case .store(let store): "store.\(store.rawValue)"
        case .ipa(let url): "ipa.\(url.lastPathComponent)"
        }
    }

    var title: String {
        switch self {
        case .store(let store): store.name
        case .ipa(let url):
            url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "Imported-", with: "")
        }
    }

    var store: StoreApp? {
        if case .store(let store) = self { return store }
        return nil
    }

    /// Whether a certificate can sign it instead of the Apple ID. Never for the stores.
    var takesCertificate: Bool {
        if case .ipa(let url) = self { return AppSources.takesCertificate(url) }
        return false
    }

    /// The IPA of a custom app, which can be customized. The stores and the apps from
    /// AltLoad's own source are always installed as they are.
    var customIPA: URL? {
        if case .ipa(let url) = self, !AppSources.isOurs(url) { return url }
        return nil
    }
}

/// The stages shown in the install flow's progress bar.
enum InstallStep: Int, CaseIterable, Identifiable, Comparable {
    case download, vpn, signIn, link, sign, install, pairing

    var id: Int { rawValue }

    func title(for target: InstallTarget) -> String {
        switch self {
        case .download: target.store == nil ? String(localized: "Prepare the IPA") : String(localized: "Download \(target.title)")
        case .vpn: String(localized: "Connect to the VPN")
        case .link: String(localized: "Open device link")
        case .signIn: String(localized: "Sign in to Apple")
        case .sign: String(localized: "Sign the app")
        case .install: String(localized: "Install the app")
        case .pairing: String(localized: "Place pairing file")
        }
    }

    var symbol: String {
        switch self {
        case .download: "arrow.down.circle"
        case .vpn: "network.badge.shield.half.filled"
        case .link: "link"
        case .signIn: "person.crop.circle.badge.checkmark"
        case .sign: "signature"
        case .install: "square.and.arrow.down.on.square"
        case .pairing: "doc.badge.gearshape"
        }
    }

    /// Share of the whole bar each step takes.
    var weight: Double {
        switch self {
        case .download: 0.15
        case .vpn: 0.03
        case .link: 0.07
        case .signIn: 0.15
        case .sign: 0.2
        case .install: 0.35
        case .pairing: 0.05
        }
    }

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// Whether a store app is on this iPhone, as last checked.
enum DevicePresence: Equatable {
    case unknown
    case checking
    /// `version` is nil when only the URL-scheme check could run.
    case installed(version: String?)
    case missing
}

/// An app AltLoad signed and installed.
struct InstalledApp: Codable, Equatable, Identifiable {
    let bundleID: String
    let name: String
    let version: String
    let teamID: String
    let expiration: Date?
    let installedAt: Date
    /// For IPAs from Files: the file in the IPA cache, used to refresh it later.
    var ipaFile: String? = nil
    /// The Apple ID that signed it, so a refresh uses the same one.
    var appleID: String? = nil
    /// The developer certificates in its provisioning profile, checked for revocation.
    var certificates: [Data]? = nil
    /// The store it was installed as, so a nightly refreshes as a nightly.
    var channel: String? = nil
    /// Entitlement keys the last signed profile granted.
    var grantedEntitlements: [String]? = nil
    /// The developer team that signed it.
    var teamName: String? = nil
    /// When its profile was last renewed in place.
    var signedAt: Date? = nil
    /// The picked certificate it was signed with (CertStore id), for a custom IPA
    /// signed with a certificate instead of an Apple ID. nil for the Apple ID flow.
    var signingCertID: String? = nil
    /// That certificate's name, for display.
    var certName: String? = nil
    /// For a customized IPA: the revision of the changes it was signed with, and the
    /// bundle ID they gave it.
    var customRevision: String? = nil
    var customBundleID: String? = nil

    var id: String { bundleID }

    /// The store it was installed from. The recorded channel comes first, so a
    /// nightly shows as the nightly and not as the regular build it shares a bundle
    /// ID with.
    var store: StoreApp? {
        if let channel, let chosen = StoreApp(rawValue: channel) { return chosen }
        return StoreApp.matching(bundleID: bundleID)
    }

    var daysLeft: Int? {
        guard let expiration else { return nil }
        return max(0, Calendar.current.dateComponents([.day], from: .now, to: expiration).day ?? 0)
    }

    /// How long before it expires to refresh it and to remind the user.
    var refreshWindow: TimeInterval {
        guard let expiration else { return 2 * 24 * 60 * 60 }
        let lifetime = expiration.timeIntervalSince(signedAt ?? installedAt)
        return lifetime > 60 * 24 * 60 * 60 ? 14 * 24 * 60 * 60 : 2 * 24 * 60 * 60
    }

    var isExpired: Bool { (expiration ?? .distantFuture) < .now }

    /// How to sign this app again.
    var refreshTarget: InstallTarget? {
        if let channel, let chosen = StoreApp(rawValue: channel) { return .store(chosen) }
        if let store { return .store(store) }
        return ipaFile.map { .ipa(StoreCatalog.cacheDirectory.appendingPathComponent($0)) }
    }

    /// Whether it can be signed again. A custom app's IPA may be deleted, and then only its
    /// profile can be renewed.
    var canSignAgain: Bool {
        guard case .ipa(let url)? = refreshTarget else { return refreshTarget != nil }
        return FileManager.default.fileExists(atPath: url.path)
    }
}

/// What happens to an app's extensions when it's signed. Same choices as SideStore.
enum ExtensionsMode: Int, CaseIterable, Identifiable {
    /// Each extension gets its own App ID. A free Apple ID only has 10 a week.
    case keep = 0
    /// Extensions are signed with the main app's profile, so only one App ID is used.
    case mainProfile = 1
    /// Extensions are taken out before signing.
    case remove = 2

    var id: Int { rawValue }

    static let defaultsKey = "install.extensionsMode"

    static var saved: ExtensionsMode {
        ExtensionsMode(rawValue: UserDefaults.standard.integer(forKey: defaultsKey)) ?? .keep
    }

    var title: String {
        switch self {
        case .keep: String(localized: "Keep Extensions")
        case .mainProfile: String(localized: "Keep, Use Main Profile")
        case .remove: String(localized: "Remove Extensions")
        }
    }

    var detail: String {
        switch self {
        case .keep: String(localized: "Widgets and other extensions get their own App IDs.")
        case .mainProfile: String(localized: "Extensions share the app's profile, so only one App ID is used. Some may not run.")
        case .remove: String(localized: "Widgets and other extensions are left out. Saves App IDs.")
        }
    }

    var symbol: String {
        switch self {
        case .keep: "puzzlepiece.extension.fill"
        case .mainProfile: "person.crop.rectangle.stack"
        case .remove: "puzzlepiece.extension"
        }
    }
}

struct TwoFactorPrompt: Identifiable, Equatable {
    struct TrustedNumber: Identifiable, Equatable, Decodable {
        let id: Int
        let number: String
    }

    let id = UUID()
    let sms: Bool
    let unknown: Bool
    let lastError: String?
    let numbers: [TrustedNumber]
    let selectedNumberID: Int?
}

/// The VPN the next step needs, for people who need another one to reach Apple.
enum VPNNeed: String {
    case tunnel, internet
}

/// Whether installs pause so the user can switch VPNs. Off by default.
enum PauseForVPN {
    static let defaultsKey = "vpn.pauseToSwitch"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: defaultsKey) }
}

/// Whether AltStore and SideStore are signed in with the Apple ID that signs them.
enum SignInHandover {
    static let defaultsKey = "signIn.handOver"
    static var isOn: Bool { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
}

struct RevokePrompt: Identifiable, Equatable {
    struct Certificate: Identifiable, Equatable, Decodable {
        let serial: String
        let name: String
        let machine: String
        /// An "Apple Development" certificate, the kind Xcode makes and signs with.
        let xcode: Bool?
        var id: String { serial }
    }

    let id = UUID()
    let certificates: [Certificate]
}

/// Drives on-device installs: fetch → download → check the loopback VPN →
/// Rust (tunnel via 10.7.0.1, Apple ID, sign, install) → remember the result.
@MainActor
final class InstallController: ObservableObject {
    static let shared = InstallController()

    enum Phase: Equatable {
        case idle
        case checking
        case downloading(Double)
        /// Waiting for the loopback VPN to be switched on. The install resumes from here.
        case needsVPN
        /// Paused until the other VPN is on (`PauseForVPN`). The install is still running.
        case switchVPN(VPNNeed)
        case working(String, Double?)
        case success(InstalledApp)
        case failed(String)
    }

    @Published var phase: Phase = .idle {
        didSet {
            logPhase(oldValue)
            InstallActivity.shared.follow(self)
            if case .success = phase { InstallQueue.shared.didInstall() }
            if !isBusy { isCancelling = false }
        }
    }
    /// The install flow on screen (full-screen cover), or nil.
    @Published var flow: InstallTarget?
    @Published private(set) var releases: [StoreApp: StoreRelease] = [:]
    /// Every version of a store that can be picked, once loaded.
    @Published private(set) var versions: [StoreApp: [StoreRelease]] = [:]
    /// Versions picked under Advanced Options. Refreshes stay on them, instead of
    /// updating, until Latest is picked again.
    @Published private(set) var pinned: [StoreApp: StoreRelease] = InstallController.savedPins
    /// The version the open flow installs, or nil for the latest.
    @Published var flowRelease: StoreRelease?
    /// For a custom IPA: the picked certificate the flow signs with, or nil for the
    /// Apple ID. Only ever set when the flow's target is an imported IPA.
    @Published var signingCert: PickedCertificate?
    @Published private(set) var catalogErrors: [StoreApp: String] = [:]
    /// Everything AltLoad installed, newest first.
    @Published private(set) var apps: [InstalledApp] = []
    @Published var twoFactor: TwoFactorPrompt? { didSet { InstallActivity.shared.follow(self) } }
    @Published var revoke: RevokePrompt? { didSet { InstallActivity.shared.follow(self) } }
    /// Where the install is, for the progress bar.
    @Published private(set) var step: InstallStep = .download
    /// Whether everything from Apple comes before the tunnel in this install (`PauseForVPN`).
    private var appleFirst = false

    /// Progress inside `step`, when known.
    @Published private(set) var stepFraction: Double?
    /// Steps this install goes through. The pairing step is added only when a
    /// SideStore-family IPA turns out to need the pairing file.
    @Published private(set) var steps: [InstallStep] = InstallStep.allCases
    /// Set after installing a SideStore-family app: whether the pairing file went in.
    @Published private(set) var pairingNote: String?
    /// What else there is to say after an install: the app's sign-in and its old data.
    @Published private(set) var notes: [String] = []
    /// Keep the signed IPA of the open flow, to share it afterwards.
    @Published var keepsSigned = false
    @Published private(set) var signedIPA: URL?
    private static let signedFolder = FileManager.default.temporaryDirectory.appendingPathComponent("signed-ipa", isDirectory: true)
    @Published private(set) var lastInstallDuration: TimeInterval?
    /// Whether each store is really on this iPhone, from the last device check.
    @Published private(set) var presence: [StoreApp: DevicePresence] = [:]

    @Published var anisetteURL: String = InstallController.savedAnisette {
        didSet {
            UserDefaults.standard.set(anisetteURL, forKey: "anisette.url")
            if anisetteURL != oldValue { AnisetteServers.forgetLastWorking() }
        }
    }

    /// AltLoad picks a working server itself unless the user chose one.
    static let defaultAnisette = AnisetteServers.automatic

    /// The saved choice. Anyone still on an old fixed default (SideStore's server, then
    /// jkcoxson's, which stopped answering on its own) moves to Automatic once.
    private static var savedAnisette: String {
        let defaults = UserDefaults.standard
        guard let saved = defaults.string(forKey: "anisette.url") else { return defaultAnisette }
        let oldDefaults = ["https://ani.sidestore.io", "https://ani.jkcoxson.com"]
        if oldDefaults.contains(saved) && !defaults.bool(forKey: "anisette.migrated.auto") {
            defaults.set(true, forKey: "anisette.migrated.auto")
            defaults.set(defaultAnisette, forKey: "anisette.url")
            return defaultAnisette
        }
        return saved
    }

    private var session: OpaquePointer?
    /// Cancel was tapped and the install is on its way out.
    @Published private(set) var isCancelling = false
    /// The store download of the running install, so Cancel can stop it.
    private var downloading: Task<URL, Error>?
    /// The app being refreshed without the install screen, to show its progress in the list.
    @Published private(set) var refreshingID: String?
    /// The last progress stage written to the log, so repeats aren't.
    private var lastLoggedStage: String?
    /// Install parked at `.needsVPN`, with the IPA already downloaded.
    private var pending: (credentials: AppleIDCredentials, target: InstallTarget, ipa: URL?)?
    /// Certificate install parked at `.needsVPN`.
    private var pendingCert: (cert: PickedCertificate, ipa: URL)?
    /// The open flow signs and installs the whole app again, even when a new profile would do.
    private var reinstalls = false
    private let appsKey = "installed.apps"
    private let legacyInstalledKey = "installed.altstore"

    var isBusy: Bool {
        if moving != nil { return true }
        switch phase {
        case .checking, .downloading, .working, .switchVPN: return true
        default: return false
        }
    }

    private init() {
        Self.clearFriendFiles()
        if let data = UserDefaults.standard.data(forKey: appsKey),
           let saved = try? JSONDecoder().decode([InstalledApp].self, from: data) {
            apps = saved
        } else if let data = UserDefaults.standard.data(forKey: legacyInstalledKey),
                  let old = try? JSONDecoder().decode(InstalledApp.self, from: data) {
            // AltLoad 1.0 only remembered AltStore.
            apps = [old]
            save()
            UserDefaults.standard.removeObject(forKey: legacyInstalledKey)
        }
    }

    /// Stable ID written into the store app as ALTServerID. AltLoad's AltServer
    /// advertises the same ID, so AltStore treats it as its own server.
    nonisolated static var serverID: String {
        if let id = UserDefaults.standard.string(forKey: "altload.serverID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "altload.serverID")
        return id
    }

    // MARK: - Catalog

    func loadCatalogs() async {
        await withTaskGroup(of: Void.self) { group in
            for store in StoreApp.allCases {
                group.addTask { await self.loadCatalog(store) }
            }
        }
    }

    func loadCatalog(_ store: StoreApp) async {
        do {
            releases[store] = try await StoreCatalog.latest(store)
            catalogErrors[store] = nil
        } catch {
            catalogErrors[store] = error.localizedDescription
        }
    }

    func loadVersions(_ store: StoreApp) async {
        guard versions[store]?.isEmpty ?? true else { return }
        versions[store] = await StoreCatalog.versions(store)
    }

    private static let pinsKey = "install.pinnedVersions"

    private static var savedPins: [StoreApp: StoreRelease] {
        guard let data = UserDefaults.standard.data(forKey: pinsKey),
              let saved = try? JSONDecoder().decode([String: StoreRelease].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: saved.compactMap { key, release in StoreApp(rawValue: key).map { ($0, release) } })
    }

    private func pin(_ release: StoreRelease?, for store: StoreApp) {
        guard pinned[store] != release else { return }
        pinned[store] = release
        let saved = Dictionary(uniqueKeysWithValues: pinned.map { ($0.key.rawValue, $0.value) })
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.pinsKey)
    }

    /// The version to install for `target`: what the open flow says, else (a refresh
    /// nobody is watching) the one it was pinned to. Nil means the latest.
    private func chosenRelease(for target: InstallTarget) -> StoreRelease? {
        if flow == target { return flowRelease }
        guard otherDevice == nil, case .store(let store) = target else { return nil }
        return pinned[store]
    }

    /// AltLoad's own record of installing `store`. It can be stale: the app may have
    /// been deleted since, or installed some other way. See `isOnDevice`.
    func installed(_ store: StoreApp) -> InstalledApp? {
        apps.first { $0.store?.base == store.base }
    }

    /// Whether `store` itself is installed, not just an app with its bundle ID: a
    /// nightly over the regular build, or the other way round, is another install.
    func isInstalledChannel(_ store: StoreApp) -> Bool {
        guard isOnDevice(store) else { return false }
        // Installed some other way: the regular build is the likely one.
        guard let record = installed(store) else { return !store.isNightly }
        return record.store == store
    }

    /// Whether `store` is on this iPhone: the device check when there is one,
    /// otherwise AltLoad's record.
    func isOnDevice(_ store: StoreApp) -> Bool {
        switch presence[store.base] {
        case .installed: true
        case .missing: false
        default: installed(store) != nil
        }
    }

    /// The version on the device if the check read it, else the recorded one.
    func installedVersion(_ store: StoreApp) -> String? {
        if case .installed(let version) = presence[store.base], let version, !version.isEmpty { return version }
        return installed(store)?.version
    }

    func updateAvailable(_ store: StoreApp) -> Bool {
        // Nightly versions are dates, not comparable with the app's own version.
        guard !store.isNightly, pinned[store] == nil else { return false }
        // The other channel is installed: that's a switch, not an update.
        if let record = installed(store), record.store != store { return false }
        return newerListed(store)
    }

    private func newerListed(_ store: StoreApp) -> Bool {
        guard isOnDevice(store), let current = installedVersion(store), let latest = releases[store] else { return false }
        return latest.version.compare(current, options: .numeric) == .orderedDescending
    }

    /// Looks for `store` on this iPhone instead of assuming it's there. With a pairing
    /// file and the loopback VPN on, reads the device's app list (which also gives the
    /// version). Otherwise asks iOS which AltStore URL schemes open.
    func checkDevice(_ requested: StoreApp = .altstore) async {
        guard !isBusy else { return }
        let store = requested.base
        if presence[store] == nil { presence[store] = .checking }

        if PairingStore.shared.selfPairing != nil, LoopbackVPN.canReachDevice,
           let deviceApps = try? await DeviceOps.listApps(interactive: false) {
            settle(installed: deviceApps)
            if let app = deviceApps.first(where: { StoreApp.matching(bundleID: $0.bundleID) == store }) {
                presence[store] = .installed(version: app.version)
            } else {
                presence[store] = .missing
            }
            return
        }

        // Fall back to the URL schemes each store registers. AltStore's
        // "altstore-<bundle ID>" tells Release and Beta apart. LiveContainer+SideStore
        // also registers "sidestore", so that one can't prove standalone SideStore.
        let app = UIApplication.shared
        func opens(_ scheme: String) -> Bool { URL(string: "\(scheme)://").map(app.canOpenURL) ?? false }
        if opens(store.queryScheme) {
            presence[store] = store == .sidestore && opens(StoreApp.sidestoreLC.queryScheme)
                ? .unknown : .installed(version: nil)
        } else if store != .altstore && store != .altstoreBeta || !opens("altstore") {
            presence[store] = .missing
        } else {
            presence[store] = .unknown
        }
    }

    // MARK: - Deactivating

    /// Apps taken off to free one of a free Apple ID's three slots, with their data
    /// kept in AltLoad until they're activated. Auto refresh leaves these alone.
    @Published private(set) var deactivated: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "apps.deactivated") ?? [])

    func isDeactivated(_ app: InstalledApp) -> Bool { deactivated.contains(app.bundleID) }

    private func setDeactivated(_ id: String, _ on: Bool) {
        if on { deactivated.insert(id) } else { deactivated.remove(id) }
        UserDefaults.standard.set(Array(deactivated), forKey: "apps.deactivated")
        updateWidgets()
    }

    /// AltLoad 2.2.0 only took an app's profile away. iOS still counts those, so they
    /// can be deactivated once more to really free the slot.
    func stillTakesSlot(_ app: InstalledApp) -> Bool { isDeactivated(app) && !AppData.isSaved(app.bundleID) }

    /// Apps whose removal started and wasn't seen through, after a crash or a lost
    /// connection. `settle` finds out what became of them.
    private var unsettled: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "apps.takingOff") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "apps.takingOff") }
    }

    private func settle(installed: [DeviceOps.DeviceApp]) {
        guard !unsettled.isEmpty, moving == nil else { return }
        for id in unsettled {
            if installed.contains(where: { $0.bundleID == id }) {
                // Still there with its data, so a copy of it would only get old.
                AppData.delete(id)
            } else if AppData.isSaved(id) {
                setDeactivated(id, true)
                AppLog.shared.info(.install, "\(id) had been taken off after all; its data is kept")
            }
        }
        unsettled = []
    }

    /// The app being taken off or given its data back, and how far along that is.
    @Published private(set) var moving: (bundleID: String, stage: String, fraction: Double?)?

    /// Takes the app off the iPhone, which is what frees its place: iOS counts every
    /// installed app. Its data is saved in AltLoad first. Returns false, with nothing
    /// done, when it keeps data in an app group and `allowShared` isn't set.
    func deactivate(_ app: InstalledApp, allowShared: Bool = false) async throws -> Bool {
        guard !isBusy, !AutoRefresh.shared.running else { throw Busy() }
        // Without its IPA it couldn't come back, and data still waiting to go back in
        // would be replaced by what's in the app now.
        guard app.canSignAgain, !hasDataWaiting(app) else { return true }
        unsettled.insert(app.bundleID)
        defer { moving = nil }
        moving = (app.bundleID, String(localized: "Saving its data…"), nil)
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        let outcome: AppData.Outcome
        do {
            outcome = try await AppData.takeOff(app.bundleID, allowShared: allowShared) { [weak self] _, fraction in
                self?.moving?.fraction = fraction
            }
        } catch {
            AppLog.shared.error(.install, "\(app.name) couldn't be taken off: \(error.localizedDescription)")
            // The connection may have gone right after the app did.
            if let installed = try? await DeviceOps.listApps(interactive: false) {
                moving = nil
                settle(installed: installed)
                if !stillTakesSlot(app), isDeactivated(app) { return true }
            }
            throw error
        }
        unsettled.remove(app.bundleID)
        guard case .removed = outcome else { return false }
        setDeactivated(app.bundleID, true)
        if let store = app.store { presence[store.base] = .missing }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminderID(app)])
        AppLog.shared.info(.install, "Took \(app.name) off and kept its data")
        return true
    }

    /// Whether `app` is installed again but its saved data couldn't go back in yet.
    func hasDataWaiting(_ app: InstalledApp) -> Bool {
        !isDeactivated(app) && AppData.isSaved(app.bundleID)
    }

    /// Another try at `hasDataWaiting`.
    func putDataBack(_ app: InstalledApp) async throws {
        guard !isBusy else { throw Busy() }
        defer { moving = nil }
        moving = (app.bundleID, String(localized: "Putting its data back…"), nil)
        try await AppData.putBack(app.bundleID) { [weak self] _, fraction in self?.moving?.fraction = fraction }
        AppLog.shared.info(.install, "Put \(app.name)'s data back")
    }

    /// Gives a reinstalled app the data it was taken off with.
    private func restoreData(of app: InstalledApp) async {
        guard deactivated.contains(app.bundleID), AppData.isSaved(app.bundleID) else { return }
        enter(.install)
        phase = .working(String(localized: "Putting its data back…"), nil)
        do {
            try await AppData.putBack(app.bundleID) { [weak self] _, fraction in
                self?.phase = .working(String(localized: "Putting its data back…"), fraction)
            }
            notes.append(String(localized: "Its data is back too."))
        } catch {
            AppLog.shared.error(.install, "\(app.name)'s data couldn't go back: \(error.localizedDescription)")
            notes.append(String(localized: "Its data couldn't go back yet, but AltLoad still has it. Before you use the app, touch and hold it in Your Apps and choose Put Data Back."))
        }
    }

    /// Signs the app again, which gives it a new profile. It counts as active once
    /// that worked, whichever way it was signed.
    func activate(_ app: InstalledApp) {
        guard !isBusy, let target = app.refreshTarget else { return }
        begin(target)
        // With the password saved there's nothing to ask, so it starts right away.
        let email = app.appleID ?? AppleIDStore.email
        guard PairingStore.shared.selfPairing != nil, let password = AppleIDStore.password(for: email) else { return }
        Task { await run(AppleIDCredentials(email: email, password: password), target: target) }
    }

    struct Busy: LocalizedError {
        var errorDescription: String? { String(localized: "AltLoad is busy with another install.") }
    }

    /// Stops listing an app. It stays on the iPhone until the user deletes it there.
    func forget(_ app: InstalledApp) {
        apps.removeAll { $0.bundleID == app.bundleID }
        setDeactivated(app.bundleID, false)
        unsettled.remove(app.bundleID)
        AppData.delete(app.bundleID)
        save()
        if let store = app.store { pin(nil, for: store) }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminderID(app)])
    }

    private func save() {
        if let data = try? JSONEncoder().encode(apps) {
            UserDefaults.standard.set(data, forKey: appsKey)
        }
        updateWidgets()
    }

    /// Leaves the widgets what they show.
    func updateWidgets() {
        let shown = apps.filter { !isDeactivated($0) }.compactMap { app in
            app.expiration.map { WidgetData.App(id: app.bundleID, name: app.name, expires: $0, isAltLoad: SelfApp.isSelf(app.bundleID)) }
        }
        if WidgetData(apps: shown).save() { WidgetCenter.shared.reloadAllTimelines() }
    }

    // MARK: - Flow

    /// The other iPhone the open flow installs on, or nil for this one.
    @Published private(set) var otherDevice: SavedPairing?

    /// The Apple ID the open flow starts with: the one that signed the app being
    /// refreshed, else the default.
    @Published private(set) var flowAppleID: String?

    /// Opens the full-screen install flow for `target`.
    /// With `device`, it goes onto someone else's iPhone instead of this one.
    /// `reinstall` signs and installs all of it again instead of only renewing its profile.
    func begin(_ target: InstallTarget, on device: SavedPairing? = nil, reinstall: Bool = false) {
        guard !isBusy else { return }
        reinstalls = reinstall
        keepsSigned = false
        signedIPA = nil
        otherDevice = device
        otherHost = ""
        separation = nil
        flowAppleID = apps.first { $0.refreshTarget == target }?.appleID
        pending = nil
        phase = .idle
        pairingNote = nil
        notes = []
        flowRelease = nil
        if device == nil, case .store(let store) = target, isOnDevice(store) { flowRelease = pinned[store] }
        // A custom IPA signed with a certificate before reopens on that certificate.
        signingCert = nil
        if device == nil, target.takesCertificate,
           let record = apps.first(where: { $0.refreshTarget == target }),
           let certID = record.signingCertID {
            signingCert = CertStore.shared.cert(id: certID)
        }
        configureSteps(for: target)
        flow = target
    }

    private func configureSteps(for target: InstallTarget) {
        steps = InstallStep.allCases.filter { $0 != .pairing }
        step = .download
        stepFraction = nil
    }

    private func enter(_ newStep: InstallStep, _ fraction: Double? = nil) {
        if newStep == .pairing && !steps.contains(.pairing) { steps.append(.pairing) }
        step = newStep
        stepFraction = fraction
        InstallActivity.shared.follow(self)
    }

    /// Whether the install is past `item`, in the order of `steps`.
    func isDone(_ item: InstallStep) -> Bool { position(item) < position(step) }

    private func position(_ item: InstallStep) -> Int { steps.firstIndex(of: item) ?? (item == .pairing ? steps.count : 0) }

    /// The step a message from the core belongs to. Some of its work for one step comes
    /// after the next has begun, and the list mustn't look like it starts over then (#33).
    private func advance(to newStep: InstallStep, _ fraction: Double?) {
        // With Apple first, a look at this iPhone before signing isn't the link step yet.
        if appleFirst, newStep == .link, position(step) < position(.vpn) { return }
        guard position(newStep) >= position(step) else { return }
        enter(newStep, fraction)
    }

    /// What the Live Activity calls the install, or nil when there's nothing to show.
    var activityTitle: String? { quiet ? nil : (current?.target ?? flow)?.title }
    var activityStep: String { (current?.target ?? flow).map { step.title(for: $0) } ?? "" }

    /// 0…1 across all steps, for the progress bar.
    var overallProgress: Double {
        let total = steps.reduce(0) { $0 + $1.weight }
        guard total > 0 else { return 0 }
        if case .success = phase { return 1 }
        let done = steps.filter(isDone).reduce(0) { $0 + $1.weight }
        return min(1, (done + step.weight * (stepFraction ?? 0)) / total)
    }

    /// Closes the flow. Ignored while an install is running.
    func finish() {
        guard !isBusy else { return }
        reinstalls = false
        keepsSigned = false
        signedIPA = nil
        try? FileManager.default.removeItem(at: Self.signedFolder)
        pending = nil
        pendingCert = nil
        signingCert = nil
        current = nil
        phase = .idle
        flow = nil
        flowRelease = nil
        otherDevice = nil
        Self.clearFriendFiles()
        InstallQueue.shared.flowClosed()
    }

    /// Signing files of other people's Apple IDs, kept only while their install is open.
    private static let friendFolder = FileManager.default.temporaryDirectory.appendingPathComponent("friend-signing", isDirectory: true)

    static func clearFriendFiles() {
        try? FileManager.default.removeItem(at: friendFolder)
    }

    // MARK: - Customized IPAs

    /// The open flow's IPA and the copy its changes moved to, if they did.
    private var separation: (from: InstallTarget, copy: URL)?

    /// The IPA the open flow signs, for the Customize screen.
    func workingIPA(_ url: URL) -> URL {
        separation.flatMap { $0.from == .ipa(url) ? $0.copy : nil } ?? url
    }

    /// A new bundle ID makes a second app. The installed one keeps its IPA and changes, and
    /// the new one gets a copy, so each refreshes as itself.
    private func separated(_ target: InstallTarget) -> InstallTarget {
        // Trying again after a failure goes on with the same copy.
        if let separation, separation.from == target { return .ipa(separation.copy) }
        guard otherDevice == nil, case .ipa(let url) = target, let app = apps.first(where: { $0.refreshTarget == target }) else { return target }
        let id = Customization.load(for: url).bundleId
        guard id != app.customBundleID ?? "" else { return target }
        let base = url.deletingPathExtension().lastPathComponent
        let copy = url.deletingLastPathComponent().appendingPathComponent("\(base) (\(id.isEmpty ? "original" : id)).ipa")
        do {
            if !FileManager.default.fileExists(atPath: copy.path) { try FileManager.default.copyItem(at: url, to: copy) }
        } catch {
            AppLog.shared.error(.install, "Couldn't copy the IPA for its new bundle ID: \(error.localizedDescription)")
            return target
        }
        Customization.move(from: url, to: copy)
        separation = (target, copy)
        return .ipa(copy)
    }

    /// Where the core leaves the signed IPA, when the user wants it.
    private func keepSigned(_ session: OpaquePointer, name: String) -> URL? {
        guard keepsSigned, !quiet, otherDevice == nil else { return nil }
        try? FileManager.default.createDirectory(at: Self.signedFolder, withIntermediateDirectories: true)
        let file = Self.signedFolder.appendingPathComponent("\(name.replacingOccurrences(of: "/", with: "-")) signed.ipa")
        try? FileManager.default.removeItem(at: file)
        altload_install_session_keep_ipa(session, file.path)
        return file
    }

    private func takeSigned(_ file: URL?) {
        signedIPA = file.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
    }

    /// Tells the core about the IPA's changes, if there are any.
    private func customize(_ session: OpaquePointer, ipa: URL) {
        // An automatic refresh keeps the app as it is; newer changes wait for the user.
        let folder = quiet ? Customization.installedFolder(for: ipa) : Customization.folder(for: ipa)
        let options = Customization.load(from: folder)
        guard !options.isEmpty else { return }
        AppLog.shared.info(.install, "Customized: \(options.tweaks.count) tweaks\(options.bundleId.isEmpty ? "" : ", bundle ID \(options.bundleId)")")
        altload_install_session_customize(session, folder.path, Customization.ellekitPath)
    }

    /// What the changes to a target are saved under. A store on someone else's iPhone is
    /// installed as it is: the changes here are for this one.
    private func changes(for target: InstallTarget) -> URL? {
        switch target {
        case .ipa(let url): url
        case .store(let store): otherDevice == nil ? Customization.key(for: store) : nil
        }
    }

    private func recordChanges(of ipa: URL, in app: inout InstalledApp) {
        if quiet {
            let before = apps.first { $0.ipaFile == ipa.lastPathComponent || $0.bundleID == app.bundleID }
            app.customRevision = before?.customRevision
            app.customBundleID = before?.customBundleID
            return
        }
        let options = Customization.load(for: ipa)
        app.customRevision = options.isEmpty ? nil : options.revision
        app.customBundleID = options.bundleId.isEmpty ? nil : options.bundleId
        Customization.installed(ipa)
    }

    // MARK: - Install

    /// Signs and installs the flow's target with this Apple ID.
    func install(with credentials: AppleIDCredentials, remember: Bool) {
        guard !isBusy, let target = flow.map(separated) else { return }
        // A friend's Apple ID isn't saved here or made the default.
        if otherDevice != nil {
            Task { await run(credentials, target: target) }
            return
        }
        AppleIDStore.email = credentials.email
        InstallQueue.shared.remember(credentials)
        if remember {
            AppleIDStore.savePassword(credentials.password, for: credentials.email)
        } else {
            AppleIDStore.deletePassword(for: credentials.email)
        }
        Task { await run(credentials, target: target) }
    }

    /// The next app of a queue, with the Apple ID given for the first one. Nothing about
    /// the saved accounts changes.
    func installQueued(with credentials: AppleIDCredentials) {
        guard !isBusy, let target = flow.map(separated), otherDevice == nil else { return }
        Task { await run(credentials, target: target) }
    }

    /// Installs on someone else's iPhone with the Apple ID typed for it. This iPhone's
    /// saved accounts aren't touched. `host` is its Wi-Fi address, or empty to look for it.
    func install(_ target: InstallTarget, on device: SavedPairing, host: String, port: Int, credentials: AppleIDCredentials) {
        guard !isBusy else { return }
        begin(target, on: device)
        otherHost = host
        otherPort = port
        Task { await run(credentials, target: target) }
    }

    private var otherHost = ""
    private var otherPort = RemotePairingPort.usualPorts[0]

    /// The address typed for the other iPhone first, then whatever Bonjour finds.
    private func otherEndpoints() async -> [SelfEndpoint] {
        var list = otherHost.isEmpty ? [] : [SelfEndpoint(host: otherHost, port: otherPort)]
        let found = await RemotePairingPort.nearby()
        // With an address, only that iPhone's own advertisements count.
        list += otherHost.isEmpty ? found : found.filter { $0.host == otherHost && $0.port != otherPort }
        return list
    }

    /// Back to the sign-in step of the current flow.
    func reset() {
        guard !isBusy else { return }
        pending = nil
        phase = .idle
    }

    /// Waits up to ~6 s for the VPN interface to come up (the loopback VPN hands control
    /// back before the tunnel is fully configured), then resumes.
    func resumeWhenVPNReady() {
        guard case .needsVPN = phase else { return }
        Task {
            for _ in 0..<12 {
                if LoopbackVPN.isActive {
                    resumeAfterVPN()
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private static let udidKey = "device.udid"
    private var switching: CheckedContinuation<Bool, Never>?

    /// Pauses the install until the VPN that `need` is about is on. False when cancelled.
    private func switchVPN(to need: VPNNeed) async -> Bool {
        endSwitch(false)
        if need == .tunnel, !isBeforeSigning { enter(.vpn) }
        AppLog.shared.info(.vpn, "Paused to switch VPNs: needs the \(need.rawValue)")
        phase = .switchVPN(need)
        guard await withCheckedContinuation({ switching = $0 }) else { return false }
        phase = .working(String(localized: "Connecting to this device…"), nil)
        guard need == .tunnel, let pairing = PairingStore.shared.selfPairing else { return true }
        // A refusal shows up as the install's own connection error.
        do { try await MobileDataLink.shared.ensure(pairingPath: pairing.fileURL.path, interactive: true) }
        catch MobileDataLink.LinkError.cancelled { return false }
        catch {}
        return true
    }

    private var isBeforeSigning: Bool { position(step) < position(.sign) }

    private func endSwitch(_ goOn: Bool) {
        let waiting = switching
        switching = nil
        waiting?.resume(returning: goOn)
    }

    /// The user has switched VPNs.
    func vpnSwitched() { endSwitch(true) }

    /// Back in AltLoad: goes on by itself once the tunnel is up. When the internet is
    /// needed only the user can tell.
    func resumeIfTunnelIsUp() {
        guard case .switchVPN(.tunnel) = phase else { return }
        Task {
            for _ in 0..<12 {
                guard case .switchVPN(.tunnel) = phase else { return }
                if LoopbackVPN.isActive { return endSwitch(true) }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Continue an install parked at `.needsVPN`, e.g. when the loopback VPN sends
    /// the user back via `altload://`.
    func resumeAfterVPN(skipCheck: Bool = false) {
        guard case .needsVPN = phase else { return }
        if let pendingCert {
            self.pendingCert = nil
            Task { await runCert(pendingCert.cert, ipa: pendingCert.ipa, skipVPNCheck: skipCheck) }
            return
        }
        guard let pending else { return }
        self.pending = nil
        Task { await run(pending.credentials, target: pending.target, ipaOverride: pending.ipa, skipVPNCheck: skipCheck) }
    }

    /// AltLoad is installing itself: it goes to the Home Screen once the install starts.
    @Published private(set) var steppingAside = false
    private var replacingItself = false
    /// Makes sure AltLoad is out of iOS's way, see `leaveForNewCopy`.
    private var leaving: Task<Void, Never>?

    /// Set while a refresh runs with nobody watching (AutoRefresh): prompts are
    /// declined instead of shown, and the reason kept here.
    private var quiet = false
    private var quietStop: String?

    /// Refreshes `app` without the install screen. Two-factor or certificate
    /// prompts end it, since nobody is there to answer. Returns the refreshed app,
    /// or why it couldn't.
    func refreshQuietly(_ app: InstalledApp, credentials: AppleIDCredentials) async -> Result<InstalledApp, QuietRefreshError> {
        guard !isBusy, flow == nil, let target = app.refreshTarget else { return .failure(.busy) }
        quiet = true
        quietStop = nil
        refreshingID = app.bundleID
        defer {
            quiet = false
            refreshingID = nil
            pending = nil
            phase = .idle
        }
        await run(credentials, target: target)
        switch phase {
        case .success(let refreshed): return .success(refreshed)
        case .needsVPN: return .failure(.vpnOff)
        case .failed(let message): return .failure(.failed(quietStop ?? message))
        default: return .failure(.failed(quietStop ?? String(localized: "The refresh stopped.")))
        }
    }

    enum QuietRefreshError: Error {
        case busy
        case vpnOff
        case failed(String)
    }

    func respond(_ response: String) {
        twoFactor = nil
        revoke = nil
        guard let session else { return }
        _ = response.withCString { altload_install_session_respond(session, $0) }
    }

    func cancel() {
        twoFactor = nil
        revoke = nil
        endSwitch(false)
        guard isBusy, moving == nil else { return }
        isCancelling = true
        downloading?.cancel()
        MobileDataLink.shared.cancel()
        if let session { altload_install_session_cancel(session) }
    }

    /// Ends the install here if Cancel was tapped since the last look.
    private func endIfCancelled() -> Bool {
        guard isCancelling else { return false }
        phase = .idle
        return true
    }

    /// The open flow's install, to start it again with another app's certificate.
    private var current: (credentials: AppleIDCredentials, target: InstallTarget)?

    /// The Apple ID the open flow signs with.
    var currentAppleID: String { current?.credentials.email ?? AppleIDStore.email }

    /// Starts the install again after SideStore handed its certificate over.
    /// After the certificate-limit question was answered with another certificate:
    /// waits for the stopped run to finish, then starts again with it.
    func retryAfterCertificateWhenIdle() {
        Task {
            for _ in 0..<50 where isBusy { try? await Task.sleep(for: .milliseconds(200)) }
            retryAfterCertificate()
        }
    }

    func retryAfterCertificate() {
        guard let current, flow == current.target || flow == separation?.from, !isBusy, otherDevice == nil else { return }
        if case .success = phase { return }
        Task { await run(current.credentials, target: current.target) }
    }

    // MARK: - Install with a picked certificate

    /// Signs and installs the open custom-IPA flow with a certificate the user picked,
    /// instead of an Apple ID. No sign-in: the certificate and its profile are enough.
    func installWithCertificate(_ cert: PickedCertificate) {
        guard !isBusy, let target = flow.map(separated), target.takesCertificate, case .ipa(let url) = target else { return }
        signingCert = cert
        Task { await runCert(cert, ipa: url) }
    }

    private func runCert(_ cert: PickedCertificate, ipa: URL, skipVPNCheck: Bool = false) async {
        current = nil
        AppLog.shared.info(.install, "Install of \(ipa.lastPathComponent) started with the certificate “\(cert.name)”")
        LoopbackVPN.logState()
        lastLoggedStage = nil
        guard let pairing = PairingStore.shared.selfPairing else {
            phase = .failed(String(localized: "There's no pairing file for this iPhone yet. Create one in Tools › Pair first."))
            return
        }

        let started = Date()
        lastInstallDuration = nil
        pairingNote = nil
        notes = []
        // A certificate install has no download or sign-in step.
        appleFirst = false
        steps = [.vpn, .link, .sign, .install]
        step = .vpn
        stepFraction = nil
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }

        // The loopback VPN has to be on so the tunnel reaches this iPhone.
        enter(.vpn)
        guard skipVPNCheck || LoopbackVPN.canReachDevice else {
            pendingCert = (cert, ipa)
            phase = .needsVPN
            return
        }
        do {
            try await MobileDataLink.shared.ensure(pairingPath: pairing.fileURL.path, interactive: true)
        } catch MobileDataLink.LinkError.cancelled {
            phase = .idle
            return
        } catch {
            phase = .failed(error.localizedDescription)
            return
        }

        let endpoints = await RemotePairingPort.endpoints()
        if endIfCancelled() { return }
        AppLog.shared.info(.vpn, "Network: \(MobileDataLink.shared.summary) · pairing ports to try: \(endpoints.map { String($0.port) }.joined(separator: ", "))")
        enter(.link)
        phase = .working(String(localized: "Connecting to this device…"), nil)
        let outcome = await runCertSession(cert: cert, ipa: ipa, pairingPath: pairing.fileURL.path, endpoints: endpoints)
        switch outcome {
        case .installed(var app, _):
            app.ipaFile = ipa.lastPathComponent
            recordChanges(of: ipa, in: &app)
            app.appleID = nil
            app.signingCertID = cert.id
            app.certName = cert.name
            apps.removeAll { $0.bundleID == app.bundleID }
            apps.insert(app, at: 0)
            save()
            setDeactivated(app.bundleID, false)
            unsettled.remove(app.bundleID)
            scheduleExpiryReminder(for: app)
            lastInstallDuration = Date().timeIntervalSince(started)
            InstallHistory.shared.note(app)
            phase = .success(app)
        case .failed(let message):
            if endIfCancelled() { return }
            AppLog.shared.error(.install, "Certificate install failed at \(step): \(message)")
            phase = message == "Cancelled." ? .idle : .failed(message)
        }
    }

    private func runCertSession(cert: PickedCertificate, ipa: URL, pairingPath: String, endpoints: [SelfEndpoint]) async -> Outcome {
        guard let session = altload_install_session_new() else {
            return .failed(String(localized: "Couldn't start an install session."))
        }
        self.session = session
        let ctx = Unmanaged.passRetained(self).toOpaque()
        let ctxBits = UInt(bitPattern: ctx)
        let sessionBits = UInt(bitPattern: session)
        let deviceName = UIDevice.current.name
        let extensionsMode = Int32(ExtensionsMode.saved.rawValue)
        customize(session, ipa: ipa)
        let kept = keepSigned(session, name: InstallTarget.ipa(ipa).title)
        defer { takeSigned(kept) }
        let p12Path = CertStore.p12URL(cert.id).path
        let profilePath = CertStore.profileURL(cert.id).path
        let password = cert.password

        let outcome: Outcome = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let session = OpaquePointer(bitPattern: sessionBits) else {
                    continuation.resume(returning: .failed(String(localized: "Invalid session.")))
                    return
                }
                var owned: [UnsafeMutablePointer<CChar>] = []
                func c(_ s: String) -> UnsafePointer<CChar>? {
                    guard let p = strdup(s) else { return nil }
                    owned.append(p)
                    return UnsafePointer(p)
                }

                let endpointBuffer = UnsafeMutablePointer<AltLoadEndpoint>.allocate(capacity: max(endpoints.count, 1))
                for (i, e) in endpoints.enumerated() {
                    endpointBuffer[i] = AltLoadEndpoint(
                        host: c(e.host),
                        port: UInt16(clamping: e.port),
                        identifier: e.identifier.flatMap { c($0) },
                        auth_tag: e.authTag.flatMap { c($0) })
                }

                var config = AltLoadCertInstallConfig(
                    p12_path: c(p12Path),
                    p12_password: c(password),
                    profile_path: c(profilePath),
                    pairing_file_path: c(pairingPath),
                    host_name: c("AltLoad"),
                    endpoints: UnsafePointer(endpointBuffer),
                    endpoint_count: endpoints.count,
                    ipa_path: c(ipa.path),
                    device_name: c(deviceName),
                    extensions_mode: extensionsMode)

                var result = AltLoadInstallResult()
                let rc = altload_cert_install_session_run(
                    session, &config,
                    installProgressCallback,
                    UnsafeMutableRawPointer(bitPattern: ctxBits), &result)

                let outcome: Outcome
                if rc == 0 {
                    let expiry = result.expiration_unix > 0
                        ? Date(timeIntervalSince1970: TimeInterval(result.expiration_unix))
                        : nil
                    var app = InstalledApp(
                        bundleID: string(result.bundle_id),
                        name: string(result.app_name).isEmpty ? ipa.deletingPathExtension().lastPathComponent : string(result.app_name),
                        version: string(result.app_version),
                        teamID: string(result.team_id),
                        expiration: expiry,
                        installedAt: .now)
                    app.certificates = string(result.certificates)
                        .split(separator: ",")
                        .compactMap { Data(hex: String($0)) }
                    outcome = .installed(app, nil)
                } else {
                    let message = string(result.error)
                    outcome = .failed(message.isEmpty ? String(localized: "Install failed (code \(rc)).") : message)
                }
                altload_install_result_free(&result)

                for p in owned {
                    memset(p, 0, strlen(p))
                    free(p)
                }
                endpointBuffer.deallocate()
                continuation.resume(returning: outcome)
            }
        }

        altload_install_session_free(session)
        self.session = nil
        Unmanaged<InstallController>.fromOpaque(ctx).release()
        return outcome
    }

    private func run(_ credentials: AppleIDCredentials, target: InstallTarget, ipaOverride: URL? = nil, skipVPNCheck: Bool = false) async {
        current = (credentials, target)
        let existing = otherDevice == nil ? apps.first { $0.refreshTarget == target } : nil
        AppLog.shared.info(.install, "\(existing == nil ? "Install" : "Refresh") of \(target.title) started\(quiet ? " (automatic)" : "") with \(credentials.email)")
        LoopbackVPN.logState()
        lastLoggedStage = nil
        guard let pairing = otherDevice ?? PairingStore.shared.selfPairing else {
            phase = .failed(String(localized: "There's no pairing file for this iPhone yet. Create one in Tools › Pair first."))
            return
        }

        let started = Date()
        lastInstallDuration = nil
        phase = .checking
        pairingNote = nil
        notes = []
        enter(.download)
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }

        // 0. An app that's already signed may only need a new profile.
        let other = otherDevice
        let pauses = PauseForVPN.isOn && other == nil && !quiet
        appleFirst = pauses
        steps = pauses ? [.download, .signIn, .sign, .vpn, .link, .install] : InstallStep.allCases.filter { $0 != .pairing }
        if pauses, LoopbackVPN.isActive {
            guard await switchVPN(to: .internet) else {
                phase = .idle
                return
            }
            phase = .checking
        }
        let chosen = chosenRelease(for: target)
        if let chosen { AppLog.shared.info(.install, "Version \(chosen.version) was picked") }
        if other == nil, !pauses, let existing, !deactivated.contains(existing.bundleID), !unsettled.contains(existing.bundleID), ipaOverride == nil, await canRenew(existing, target: target, credentials: credentials) {
            enter(.vpn)
            guard skipVPNCheck || LoopbackVPN.canReachDevice else {
                pending = (credentials, target, nil)
                phase = .needsVPN
                return
            }
            do {
                try await MobileDataLink.shared.ensure(pairingPath: pairing.fileURL.path, interactive: !quiet)
            } catch MobileDataLink.LinkError.cancelled {
                phase = .idle
                return
            } catch {
                phase = .failed(error.localizedDescription)
                return
            }
            if endIfCancelled() { return }
            enter(.link)
            phase = .working(String(localized: "Connecting to this device…"), nil)
            switch await renew(existing, credentials: credentials, pairingPath: pairing.fileURL.path) {
            case .renewed(let app):
                apps.removeAll { $0.bundleID == app.bundleID }
                apps.insert(app, at: 0)
                save()
                setDeactivated(app.bundleID, false)
                AutoRefresh.shared.signedAgain(app.bundleID)
                scheduleExpiryReminder(for: app)
                if case .store(let store) = target { pin(chosen, for: store) }
                lastInstallDuration = Date().timeIntervalSince(started)
                RefusedSignIns.clear(credentials.email)
                phase = .success(app)
                return
            case .reinstall(let reason):
                if endIfCancelled() { return }
                AppLog.shared.info(.install, "\(existing.name) needs a full install: \(reason)")
                phase = .checking
                enter(.download)
            case .failed(let message):
                if endIfCancelled() { return }
                if needsVPNAfterAll(message) {
                    pending = (credentials, target, nil)
                    phase = .needsVPN
                    return
                }
                fail(message, credentials: credentials)
                return
            }
        }

        // Installing itself again closes AltLoad, so that's never done behind the user's back.
        let replacesItself = other == nil && target.store == .altload && SelfApp.isSelf(existing?.bundleID)
        if replacesItself, quiet {
            fail(String(localized: "AltLoad has to close to install itself again. Open it and refresh it by hand."), credentials: credentials)
            return
        }
        let keepAlive = KeepAlive()
        if replacesItself { keepAlive.startAudio() }
        steppingAside = replacesItself
        replacingItself = replacesItself
        defer {
            steppingAside = false
            replacingItself = false
            leaving?.cancel()
            leaving = nil
            if replacesItself { keepAlive.stopAudio() }
        }

        if endIfCancelled() { return }

        // 1. The IPA.
        let ipa: URL
        if let ipaOverride {
            ipa = ipaOverride
        } else if existing != nil, other == nil, RefreshMode.saved == .savedCopy, case .store(let store) = target,
                  chosen == nil, pinned[store] == nil,
                  let cached = StoreCatalog.newestCachedIPA(store) {
            ipa = cached
        } else {
            switch target {
            case .ipa(let url):
                ipa = url
            case .store(let store):
                if chosen == nil, releases[store] == nil { await loadCatalog(store) }
                if let release = chosen ?? releases[store] {
                    if endIfCancelled() { return }
                    let exactly = chosen != nil
                    let download = Task {
                        try await StoreCatalog.download(store, release, exactly: exactly) { fraction in
                            Task { @MainActor in
                                guard self.downloading != nil else { return }
                                self.phase = .downloading(fraction)
                                self.enter(.download, fraction)
                            }
                        }
                    }
                    downloading = download
                    defer { downloading = nil }
                    do {
                        ipa = try await download.value
                        downloading = nil
                    } catch {
                        downloading = nil
                        if endIfCancelled() { return }
                        // A picked version is never swapped for another one.
                        guard chosen == nil, let cached = StoreCatalog.newestCachedIPA(store) else {
                            phase = .failed(String(localized: "Couldn't download \(store.name): \(error.localizedDescription)"))
                            return
                        }
                        ipa = cached
                    }
                } else if let cached = StoreCatalog.newestCachedIPA(store) {
                    ipa = cached
                } else {
                    phase = .failed(catalogErrors[store] ?? String(localized: "Couldn't reach the \(store.name) source."))
                    return
                }
            }
        }

        if case .ipa(let url) = target, ipaOverride == nil, !FileManager.default.fileExists(atPath: url.path) {
            fail(String(localized: "\(existing?.name ?? target.title): AltLoad no longer has its IPA. Install it again."), credentials: credentials)
            return
        }

        // What can't work is said now, not after minutes of signing.
        if let problem = await Self.problem(with: ipa, options: changes(for: target).map { Customization.load(for: $0) }, onThisIPhone: other == nil) {
            fail(problem, credentials: credentials)
            return
        }

        if endIfCancelled() { return }

        // 2. the loopback VPN has to be on so 10.7.0.1 loops back into this iPhone.
        if !pauses { enter(.vpn) }
        if other == nil && !pauses && !skipVPNCheck && !LoopbackVPN.canReachDevice {
            pending = (credentials, target, ipa)
            phase = .needsVPN
            return
        }
        var endpoints = other == nil ? await RemotePairingPort.endpoints() : await otherEndpoints()
        if other != nil && endpoints.isEmpty {
            phase = .failed(String(localized: "Couldn't find the other iPhone. Keep it unlocked and on the same Wi-Fi as this one, or type its IP address, then try again."))
            return
        }

        if other == nil, !pauses {
            do {
                try await MobileDataLink.shared.ensure(pairingPath: pairing.fileURL.path, interactive: !quiet)
            } catch MobileDataLink.LinkError.cancelled {
                phase = .idle
                return
            } catch {
                phase = .failed(error.localizedDescription)
                return
            }
        }

        if endIfCancelled() { return }

        // 3. Rust does the rest.
        if other == nil {
            AppLog.shared.info(.vpn, "Network: \(MobileDataLink.shared.summary) · pairing ports to try: \(endpoints.map { String($0.port) }.joined(separator: ", "))")
        }
        enter(.signIn)
        phase = .working(String(localized: "Connecting to this device…"), nil)
        func session() async -> Outcome {
            await runSession(
                credentials: credentials,
                pairingPath: pairing.fileURL.path,
                endpoints: endpoints,
                ipa: ipa,
                fallbackName: target.title,
                existingBundleID: existing?.bundleID,
                customIPA: target.store == nil,
                changes: changes(for: target),
                pauses: pauses,
                handsOver: target.store?.takesSignIn == true && SignInHandover.isOn)
        }
        var outcome = await session()
        if case .failed = outcome, endIfCancelled() { return }
        if other == nil, !pauses, case .failed(let message) = outcome, needsVPNAfterAll(message) {
            pending = (credentials, target, ipa)
            phase = .needsVPN
            return
        }
        if other == nil, !pauses, case .failed(let message) = outcome, message.contains("Couldn't open a tunnel") {
            // Each fallback is tried at most once. The Apple sign-in is kept for a while,
            // so going again doesn't ask for a code, and the download is already here.
            if !quiet, MobileDataLink.shared.shouldDoubtLocalNetwork(after: message) {
                // A Personal Hotspot or a cable can look like Wi-Fi, but iOS treats it as
                // mobile data and refuses the tunnel; the Airplane Mode steps work (#37).
                do {
                    try await MobileDataLink.shared.ensure(pairingPath: pairing.fileURL.path, interactive: true)
                } catch MobileDataLink.LinkError.cancelled {
                    phase = .idle
                    return
                } catch {
                    phase = .failed(error.localizedDescription)
                    return
                }
            } else if LoopbackVPN.isActive {
                // iOS may have taken AltLoad's end of the tunnel away in the background,
                // or the iPhone moved its pairing service to another port.
                AppLog.shared.info(.vpn, "Couldn't connect; restarting AltLoad's tunnel end and looking for the port again")
                LoopbackVPN.restartResponder()
                try? await Task.sleep(for: .seconds(1.5))
                endpoints = await RemotePairingPort.endpoints()
            }
            if endIfCancelled() { return }
            if LoopbackVPN.isActive || MobileDataLink.shared.isNeeded {
                enter(.signIn)
                phase = .working(String(localized: "Connecting to this device…"), nil)
                outcome = await session()
                if case .failed = outcome { AppLog.shared.info(.vpn, "The second try didn't connect either") }
            }
        }

        switch outcome {
        case .installed(var app, let teamNote):
            if let teamNote { TeamSettings.shared.fallBack(for: credentials.email, note: teamNote) }
            if case .ipa(let url) = target {
                app.ipaFile = url.lastPathComponent
                recordChanges(of: url, in: &app)
            }
            if case .store(let store) = target {
                app.channel = store.rawValue
                if other == nil, let key = Customization.key(for: store) { recordChanges(of: key, in: &app) }
                if other == nil { pin(chosen, for: store) }
            }
            app.appleID = credentials.email
            // Another copy of AltLoad, now with the user's own Apple ID: it takes over from this one.
            if target.store == .altload, !SelfApp.isSelf(app.bundleID), let mine = PairingStore.shared.selfPairing, other == nil {
                enter(.pairing)
                phase = .working(String(localized: "Moving your settings over…"), nil)
                do {
                    try await SelfHandover.give(to: app.bundleID, pairing: mine.fileURL)
                    notes.append(String(localized: "The new AltLoad has your settings, your apps and this iPhone's pairing file. Open it once, then you can delete this one."))
                } catch {
                    AppLog.shared.error(.install, "Couldn't hand over to the new AltLoad: \(error.localizedDescription)")
                    notes.append(String(localized: "Your settings couldn't be moved to the new AltLoad. Use Settings › Backup & Restore, and pair again there."))
                }
            }
            // Someone else's iPhone keeps track of its own apps.
            if other != nil {
                lastInstallDuration = Date().timeIntervalSince(started)
                phase = .success(app)
                return
            }
            // SideStore-family apps, LiveContainer's built-in SideStore included, and
            // Husk need this iPhone's pairing file in their Documents.
            // An app with its own JIT helper is told apart by the store that was
            // picked, since its bundle ID is whatever its build chose.
            await restoreData(of: app)
            var builtInJIT = false
            if case .store(let store) = target { builtInJIT = store.hasBuiltInJIT }
            if PairingDestination.placesAutomatically(app.bundleID) || builtInJIT {
                await placePairingFile(in: app.bundleID, pairing: pairing.fileURL, stikJIT: builtInJIT)
            }
            apps.removeAll { $0.bundleID == app.bundleID }
            apps.insert(app, at: 0)
            save()
            setDeactivated(app.bundleID, false)
            // Newly installed, so a copy from a removal that broke off may be the only one.
            unsettled.remove(app.bundleID)
            scheduleExpiryReminder(for: app)
            if let store = app.store { presence[store.base] = .installed(version: app.version) }
            lastInstallDuration = Date().timeIntervalSince(started)
            AutoRefresh.shared.signedAgain(app.bundleID)
            AppSources.shared.noteInstalled(app)
            InstallHistory.shared.note(app)
            RefusedSignIns.clear(credentials.email)
            phase = .success(app)
        case .failed(let message):
            fail(message, credentials: credentials)
        }
    }

    private func fail(_ message: String, credentials: AppleIDCredentials) {
        if endIfCancelled() { return }
        AppleIDStore.forgetPasswordIfRejected(message: message, email: credentials.email)
        if message == "Cancelled." {
            phase = .idle
        } else if message.contains("(503)") || message.localizedCaseInsensitiveContains("try switching to another anisette server") || message.contains("Apple turned down the sign-in. It answers") {
            // The core's message already says what to do.
            phase = .failed(message)
        } else if message.localizedCaseInsensitiveContains("anisette") || message.contains("-80045") || message.contains("-45061") || message.contains("-29004") {
            phase = .failed(message + String(localized: "\n\nApple refused the sign-in data from the anisette servers AltLoad tried. Open Settings › Anisette, tap Reset Anisette Data, and try again in a few minutes."))
        } else {
            phase = .failed(message)
        }
    }

    /// Why an IPA can't be installed: it needs a newer iOS, or there's no room for it.
    private static func problem(with ipa: URL, options: CustomOptions?, onThisIPhone: Bool) async -> String? {
        guard let contents = try? await AppContents.read(ipa) else { return nil }
        let minimum = options.flatMap { $0.minimumOs.isEmpty ? nil : $0.minimumOs } ?? contents.minimum
        let mine = ProcessInfo.processInfo.versionText
        if onThisIPhone, !minimum.isEmpty, AppSources.isNewer(minimum, than: mine) {
            return String(localized: "This app needs iOS \(minimum) or later, and this iPhone has iOS \(mine). Pick an older version of the app, or update iOS.")
        }
        // It's unpacked here to be signed, whichever iPhone it's for.
        let size = contents.files.reduce(0) { $0 + $1.size }
        let free = (try? StoreCatalog.cacheDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
        if free > 0, free < size {
            let format = { (n: Int64) in ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
            return String(localized: "There isn't enough space. The app takes \(format(size)) to sign, and \(format(free)) is free on this iPhone.")
        }
        return nil
    }

    // MARK: - Renewing in place

    /// Whether a refresh of `app` can be a new profile instead of a new install: nothing
    /// newer to install, no entitlements to add, the same Apple ID, and not revoked.
    private func canRenew(_ app: InstalledApp, target: InstallTarget, credentials: AppleIDCredentials) async -> Bool {
        let itself = quiet && SelfApp.isSelf(app.bundleID)
        guard !reinstalls, !keepsSigned, RefreshMode.saved == .smart || itself, !AutoRefresh.shared.revoked.contains(app.bundleID),
              let signer = app.appleID, signer.caseInsensitiveCompare(credentials.email) == .orderedSame else { return false }
        let freeTeam = TeamSettings.shared.isFreeTeam(for: credentials.email)
        if itself { return true }
        guard EntitlementSettings.shared.requestValue(for: app.bundleID, freeTeam: freeTeam).isEmpty else { return false }
        guard case .store(let store) = target else {
            guard case .ipa(let url) = target else { return false }
            if quiet { return true }
            let options = Customization.load(for: url)
            // Changes made since it was signed need a full install.
            return (options.isEmpty ? nil : options.revision) == app.customRevision
        }
        if store.isNightly { return false }
        if !quiet, let key = Customization.key(for: store) {
            let options = Customization.load(for: key)
            guard (options.isEmpty ? nil : options.revision) == app.customRevision else { return false }
        }
        if let chosen = chosenRelease(for: target) { return chosen.version == app.version }
        if releases[store] == nil { await loadCatalog(store) }
        // Not updateAvailable: going back to Latest has to install it.
        return !newerListed(store)
    }

    private func existingTeam(_ bundleID: String?) -> String? {
        apps.first { $0.bundleID == bundleID }.flatMap { $0.teamID.isEmpty ? nil : $0.teamID }
    }

    /// The connection without a VPN didn't come about, so the install waits for the VPN.
    private func needsVPNAfterAll(_ message: String) -> Bool {
        guard message.contains("Couldn't open a tunnel"), !LoopbackVPN.isActive, !MobileDataLink.shared.isNeeded else { return false }
        DirectLink.noteFailure()
        return true
    }

    private enum RenewOutcome {
        case renewed(InstalledApp)
        case reinstall(String)
        case failed(String)
    }

    private func renew(_ app: InstalledApp, credentials: AppleIDCredentials, pairingPath: String) async -> RenewOutcome {
        guard let session = altload_install_session_new(),
              let data = try? JSONSerialization.data(withJSONObject: ["bundleIds": [app.bundleID]]) else {
            return .reinstall("no session")
        }
        let request = String(decoding: data, as: UTF8.self)
        self.session = session
        let ctx = Unmanaged.passRetained(self).toOpaque()
        let ctxBits = UInt(bitPattern: ctx)
        let sessionBits = UInt(bitPattern: session)
        let endpoints = await RemotePairingPort.endpoints()
        let anisette = await AnisetteServers.shared.signInList(preferred: anisetteURL)
        if let teamID = TeamSettings.shared.teamID(for: credentials.email) ?? (app.teamID.isEmpty ? nil : app.teamID) {
            teamID.withCString { altload_install_session_set_team(session, $0) }
        }

        let (code, output): (Int32, String) = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let session = OpaquePointer(bitPattern: sessionBits) else {
                    continuation.resume(returning: (1, ""))
                    return
                }
                var owned: [UnsafeMutablePointer<CChar>] = []
                func c(_ s: String) -> UnsafePointer<CChar>? {
                    guard let p = strdup(s) else { return nil }
                    owned.append(p)
                    return UnsafePointer(p)
                }
                let endpointBuffer = endpoints.cArray(c)
                var config = AltLoadInstallConfig(
                    apple_id: c(credentials.email),
                    password: c(credentials.password),
                    anisette_url: c(anisette),
                    pairing_file_path: c(pairingPath),
                    host_name: c("AltLoad"),
                    endpoints: UnsafePointer(endpointBuffer),
                    endpoint_count: endpoints.count,
                    ipa_path: nil, device_name: nil, machine_name: nil, server_id: nil,
                    capabilities: nil, extensions_mode: 0)
                var out: UnsafeMutablePointer<CChar>?
                let rc = altload_renew_profiles_run(
                    session, &config, request,
                    installProgressCallback, installPromptCallback,
                    UnsafeMutableRawPointer(bitPattern: ctxBits), &out)
                let text = out.map { String(cString: $0) } ?? ""
                if let out { altload_string_free(out) }
                // Wipe secrets before freeing.
                for p in owned {
                    memset(p, 0, strlen(p))
                    free(p)
                }
                endpointBuffer.deallocate()
                continuation.resume(returning: (rc, text))
            }
        }
        altload_install_session_free(session)
        self.session = nil
        Unmanaged<InstallController>.fromOpaque(ctx).release()
        twoFactor = nil
        revoke = nil

        guard code == 0 else {
            return .failed(output.isEmpty ? String(localized: "Refresh failed (code \(code)).") : output)
        }
        let json = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any]
        guard let row = (json?["results"] as? [[String: Any]])?.first(where: { $0["bundleId"] as? String == app.bundleID }),
              row["status"] as? String == "renewed", let expires = row["expires"] as? Double, expires > 0 else {
            let row = (json?["results"] as? [[String: Any]])?.first
            return .reinstall(row?["reason"] as? String ?? "no result")
        }
        var renewed = InstalledApp(
            bundleID: app.bundleID, name: app.name, version: app.version, teamID: app.teamID,
            expiration: Date(timeIntervalSince1970: expires), installedAt: app.installedAt)
        renewed.ipaFile = app.ipaFile
        renewed.appleID = app.appleID
        renewed.channel = app.channel
        renewed.grantedEntitlements = app.grantedEntitlements
        renewed.teamName = app.teamName
        renewed.signedAt = .now
        renewed.certificates = (row["certificates"] as? String).map {
            $0.split(separator: ",").compactMap { Data(hex: String($0)) }
        } ?? app.certificates
        return .renewed(renewed)
    }

    private enum Outcome {
        case installed(InstalledApp, String?)
        case failed(String)
    }

    /// What the core reports about a finished install.
    private struct InstallDetails {
        let teamName: String?
        let teamNote: String?
        /// "given", why the app couldn't be signed in, or nil when it takes no sign-in.
        let signIn: String?
        let entitlements: [String]

        init?(session: OpaquePointer) {
            guard let raw = altload_install_session_details(session) else { return nil }
            let text = String(cString: raw)
            altload_string_free(raw)
            guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
            let team = json["team"] as? [String: Any]
            let name = team?["name"] as? String ?? ""
            let id = team?["id"] as? String ?? ""
            teamName = name.isEmpty ? (id.isEmpty ? nil : id) : name
            teamNote = json["teamNote"] as? String
            signIn = json["signIn"] as? String
            entitlements = (json["entitlements"] as? [String: Any])?.keys.sorted() ?? []
        }
    }

    private func historyName(_ target: InstallTarget) -> String {
        apps.first { $0.refreshTarget == target }?.name ?? target.title
    }

    private func logPhase(_ old: Phase) {
        guard phase != old else { return }
        switch phase {
        case .needsVPN:
            AppLog.shared.info(.vpn, "VPN is off, install waits for it")
        case .success(let app):
            let until = app.expiration?.formatted(date: .abbreviated, time: .omitted) ?? "?"
            let took = lastInstallDuration.map { String(format: " in %.0f s", $0) } ?? ""
            AppLog.shared.info(.install, "Installed \(app.name) \(app.version) (\(app.bundleID)) with team \(app.teamName ?? app.teamID)\(took), valid until \(until)")
            RefreshHistory.shared.add(app.name, problem: nil, automatic: quiet)
            if AppOpener.opensAfterInstall, !quiet, otherDevice == nil, !keepsSigned, !InstallQueue.shared.isActive, app.store?.needsJIT != true, !SelfApp.isSelf(app.bundleID) {
                Task {
                    do { try await AppOpener.open(app) } catch {
                        AppLog.shared.error(.install, "Couldn't open \(app.name): \(error.localizedDescription)")
                        notes.append(String(localized: "\(app.name) couldn't be opened by itself. Open it from the Home Screen."))
                    }
                }
            }
            if let granted = app.grantedEntitlements {
                AppLog.shared.info(.install, "Profile entitlements: \(granted.joined(separator: ", "))")
            }
        case .failed(let message):
            AppLog.shared.error(.install, "Install failed at \(step): \(message)")
            if let name = current.map({ historyName($0.target) }) {
                RefreshHistory.shared.add(name, problem: quietStop ?? message, automatic: quiet)
            }
        case .idle:
            switch old {
            case .checking, .downloading, .working, .switchVPN: AppLog.shared.info(.install, "Install cancelled")
            default: break
            }
        default:
            break
        }
    }

    private func runSession(
        credentials: AppleIDCredentials,
        pairingPath: String,
        endpoints: [SelfEndpoint],
        ipa: URL,
        fallbackName: String,
        existingBundleID: String?,
        customIPA: Bool,
        changes: URL?,
        pauses: Bool,
        handsOver: Bool
    ) async -> Outcome {
        guard let session = altload_install_session_new() else {
            return .failed(String(localized: "Couldn't start an install session."))
        }
        self.session = session
        let ctx = Unmanaged.passRetained(self).toOpaque()
        let ctxBits = UInt(bitPattern: ctx)
        let sessionBits = UInt(bitPattern: session)
        let anisette = await AnisetteServers.shared.signInList(preferred: anisetteURL)
        let serverID = Self.serverID
        let deviceName = otherDevice?.displayName ?? UIDevice.current.name
        let freeTeam = TeamSettings.shared.isFreeTeam(for: credentials.email)
        let capabilities = EntitlementSettings.shared.requestValue(for: existingBundleID, freeTeam: freeTeam, customIPA: customIPA)
        let extensionsMode = Int32(ExtensionsMode.saved.rawValue)
        // An app stays on the team that signed it, or it would be installed twice.
        let teamID = TeamSettings.shared.teamID(for: credentials.email) ?? existingTeam(existingBundleID)
        AppLog.shared.info(.install, "Team: \(teamID ?? "automatic") · entitlements: \(capabilities.isEmpty ? "none" : capabilities) · extensions mode \(extensionsMode)")
        if let teamID {
            teamID.withCString { altload_install_session_set_team(session, $0) }
        }
        if let changes { customize(session, ipa: changes) }
        let kept = keepSigned(session, name: fallbackName)
        defer { takeSigned(kept) }
        altload_install_session_give_sign_in(session, handsOver)
        // Off when null. The UDID saves a switch; the core looks in the pairing file too.
        if pauses { (UserDefaults.standard.string(forKey: Self.udidKey) ?? "").withCString { altload_install_session_pause_for_vpn(session, $0) } }
        // A friend's signing key isn't left on this iPhone.
        if otherDevice != nil, !AppleIDStore.accounts.contains(where: { $0.caseInsensitiveCompare(credentials.email) == .orderedSame }) {
            let folder = Self.friendFolder.appendingPathComponent(credentials.email.lowercased().filter { $0.isLetter || $0.isNumber }, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            folder.path.withCString { altload_install_session_set_private_folder(session, $0) }
        }

        let isFriend = otherDevice != nil
        let (outcome, signIn): (Outcome, String?) = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let session = OpaquePointer(bitPattern: sessionBits) else {
                    continuation.resume(returning: (.failed(String(localized: "Invalid session.")), nil))
                    return
                }
                var owned: [UnsafeMutablePointer<CChar>] = []
                func c(_ s: String) -> UnsafePointer<CChar>? {
                    guard let p = strdup(s) else { return nil }
                    owned.append(p)
                    return UnsafePointer(p)
                }

                let endpointBuffer = UnsafeMutablePointer<AltLoadEndpoint>.allocate(capacity: max(endpoints.count, 1))
                for (i, e) in endpoints.enumerated() {
                    endpointBuffer[i] = AltLoadEndpoint(
                        host: c(e.host),
                        port: UInt16(clamping: e.port),
                        identifier: e.identifier.flatMap { c($0) },
                        auth_tag: e.authTag.flatMap { c($0) })
                }

                var config = AltLoadInstallConfig(
                    apple_id: c(credentials.email),
                    password: c(credentials.password),
                    anisette_url: c(anisette),
                    pairing_file_path: c(pairingPath),
                    host_name: c("AltLoad"),
                    endpoints: UnsafePointer(endpointBuffer),
                    endpoint_count: endpoints.count,
                    ipa_path: c(ipa.path),
                    device_name: c(deviceName),
                    machine_name: c(CertificateName.current),
                    server_id: c(serverID),
                    capabilities: c(capabilities),
                    extensions_mode: extensionsMode)

                var result = AltLoadInstallResult()
                let rc = altload_install_session_run(
                    session, &config,
                    installProgressCallback, installPromptCallback,
                    UnsafeMutableRawPointer(bitPattern: ctxBits), &result)

                let outcome: Outcome
                var signIn: String?
                if rc == 0 {
                    let expiry = result.expiration_unix > 0
                        ? Date(timeIntervalSince1970: TimeInterval(result.expiration_unix))
                        : Calendar.current.date(byAdding: .day, value: 7, to: .now)
                    var app = InstalledApp(
                        bundleID: string(result.bundle_id),
                        name: string(result.app_name).isEmpty ? fallbackName : string(result.app_name),
                        version: string(result.app_version),
                        teamID: string(result.team_id),
                        expiration: expiry,
                        installedAt: .now)
                    app.certificates = string(result.certificates)
                        .split(separator: ",")
                        .compactMap { Data(hex: String($0)) }
                    let details = InstallDetails(session: session)
                    app.grantedEntitlements = details?.entitlements
                    app.teamName = details?.teamName
                    let udid = string(result.udid)
                    if !isFriend, !udid.isEmpty { UserDefaults.standard.set(udid, forKey: Self.udidKey) }
                    signIn = details?.signIn
                    outcome = .installed(app, details?.teamNote)
                } else {
                    let message = string(result.error)
                    outcome = .failed(message.isEmpty ? String(localized: "Install failed (code \(rc)).") : message)
                }
                altload_install_result_free(&result)

                // Wipe secrets before freeing.
                for p in owned {
                    memset(p, 0, strlen(p))
                    free(p)
                }
                endpointBuffer.deallocate()
                continuation.resume(returning: (outcome, signIn))
            }
        }

        altload_install_session_free(session)
        self.session = nil
        Unmanaged<InstallController>.fromOpaque(ctx).release()
        twoFactor = nil
        revoke = nil
        if let signIn {
            AppLog.shared.info(.install, "Sign-in for the app: \(signIn)")
            notes.append(signIn == "given"
                ? String(localized: "It gets your Apple ID when you first open it, so you don't have to type it there. Apple may still ask for a code once.")
                : String(localized: "Your Apple ID couldn't be given to the app, so sign in there yourself."))
        }
        return outcome
    }

    // MARK: - Callbacks from Rust (hopped to main)

    /// Copies the pairing file into a freshly installed app that needs one. Not fatal:
    /// the app still works once the file is added from Tools › Pairing File to Apps.
    private func placePairingFile(in bundleID: String, pairing: URL, stikJIT: Bool = false) async {
        enter(.pairing)
        phase = .working(String(localized: "Placing pairing file…"), nil)
        do {
            try await PairingDestination.place(pairing, in: bundleID, stikJIT: stikJIT)
            // iOS caches an app's settings once it has run, until the next restart.
            var note = String(localized: "This iPhone's pairing file is already inside the app. If the app still asks for it, restart your iPhone.")
            if PairingDestination.isSideStore(bundleID) {
                note += "\n\n" + String(localized: "If SideStore still can't sign in (503), use Tools › Pairing Files › Fix SideStore Sign-In.")
            }
            pairingNote = note
        } catch {
            pairingNote = String(localized: "Couldn't place the pairing file (\(error.localizedDescription)). Add it from Tools › Pairing File to Apps.")
        }
    }

    fileprivate func updateProgress(_ stage: String, _ fraction: Double) {
        guard isBusy else { return }
        if stage != lastLoggedStage {
            lastLoggedStage = stage
            AppLog.shared.info(.install, stage)
        }
        // Said for the log only; the screen keeps the step it's on.
        if stage.hasPrefix("Note: ") { return }
        if stage.hasPrefix("Warning: ") {
            let note = String(stage.dropFirst("Warning: ".count))
            if !notes.contains(note) { notes.append(note) }
            return
        }
        let value: Double? = fraction < 0 ? nil : fraction
        let lower = stage.lowercased()
        if lower.hasPrefix("signing in") || lower.hasPrefix("registering")
            || lower.hasPrefix("loading your developer") || lower.hasPrefix("using team") || lower.hasPrefix("team ") {
            advance(to: .signIn, value)
        } else if lower.hasPrefix("signing the app in") {
            advance(to: .install, value)
        } else if lower.hasPrefix("signing") || lower.hasPrefix("enabling entitlements")
                    || lower.hasPrefix("preparing altstore") {
            advance(to: .sign, value)
        } else if lower.hasPrefix("installing") {
            advance(to: .install, value)
            leaveForNewCopy(value ?? 0)
            if steppingAside {
                steppingAside = false
                Task {
                    // Long enough to read why AltLoad closes.
                    try? await Task.sleep(for: .seconds(3))
                    SelfApp.stepAside()
                }
            }
        } else {
            advance(to: .link, value)
        }
        phase = .working(stage, fraction < 0 ? nil : fraction)
    }

    /// iOS waits for AltLoad to close before it puts the new copy in place, and the install
    /// stopped at 70% when it stayed open (#71). iOS has all of the app by then and finishes
    /// without AltLoad.
    private func leaveForNewCopy(_ fraction: Double) {
        /// The core's UPLOAD_SHARE: from here on iOS is installing.
        let uploaded = 0.7
        guard replacingItself, fraction >= uploaded else {
            // Sent again in another way.
            leaving?.cancel()
            leaving = nil
            return
        }
        guard leaving == nil else { return }
        leaving = Task { [weak self] in
            var last = -1.0
            while let now = self?.stepFraction, now > last {
                last = now
                SelfApp.stepAside()
                try? await Task.sleep(for: .seconds(10))
                if Task.isCancelled { return }
            }
            guard let self, case .working = self.phase, !self.isCancelling else { return }
            AppLog.shared.info(.install, "iOS is waiting for AltLoad to close, closing it")
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
            exit(0)
        }
    }

    fileprivate func presentPrompt(kind: Int32, json: Data) {
        if kind == 4 {
            let need = (try? JSONDecoder().decode([String: String].self, from: json))?["need"].flatMap(VPNNeed.init) ?? .tunnel
            Task { respond(await switchVPN(to: need) ? "go" : "abort") }
            return
        }
        AppLog.shared.info(.install, kind == 1 ? "Apple asked for a two-factor code" : "No free certificate slot, asking which to revoke")
        if quiet {
            quietStop = kind == 1
                ? String(localized: "Apple asked for a two-factor code.")
                : String(localized: "This Apple ID has no free certificate slot, so one has to be revoked.")
            respond("abort")
            return
        }
        switch kind {
        case 1:
            struct Payload: Decodable {
                let unknown: Bool
                let sms: Bool
                let lastError: String?
                let selectedNumberId: Int?
                let numbers: [TwoFactorPrompt.TrustedNumber]
            }
            guard let p = try? JSONDecoder().decode(Payload.self, from: json) else {
                respond("devices")
                return
            }
            twoFactor = TwoFactorPrompt(
                sms: p.sms, unknown: p.unknown, lastError: p.lastError,
                numbers: p.numbers, selectedNumberID: p.selectedNumberId)
        case 2:
            let certs = (try? JSONDecoder().decode([RevokePrompt.Certificate].self, from: json)) ?? []
            revoke = RevokePrompt(certificates: certs)
        default:
            respond("abort")
        }
    }

    // MARK: - AltLoad itself

    /// Lists this copy of AltLoad with the other apps when an Apple ID signed it, so it's
    /// refreshed and reminded about like them. altpair installs it, and nothing recorded that.
    func adoptSelf() {
        guard let me = SelfApp.current else { return }
        let before = apps.first { $0.bundleID == me.bundleID }
        // Renewing puts a newer profile on the iPhone than the one inside the app.
        if let before, before.version == me.version, let known = before.expiration, known >= me.expiration { return }
        let renewed = before?.expiration.map { $0 > me.expiration } ?? false
        var app = InstalledApp(
            bundleID: me.bundleID, name: "AltLoad", version: me.version, teamID: me.teamID,
            expiration: renewed ? before?.expiration : me.expiration, installedAt: me.signedAt ?? .now)
        app.appleID = before?.appleID ?? (AppleIDStore.email.isEmpty ? nil : AppleIDStore.email)
        app.certificates = renewed ? before?.certificates : me.certificates
        app.channel = StoreApp.altload.rawValue
        app.teamName = me.teamName
        app.signedAt = renewed ? before?.signedAt : me.signedAt
        apps.removeAll { $0.bundleID == app.bundleID }
        apps.append(app)
        save()
        if !renewed { AutoRefresh.shared.signedAgain(app.bundleID) }
        scheduleExpiryReminder(for: app)
        AppLog.shared.info(.install, "AltLoad itself is signed until \(me.expiration.formatted(date: .abbreviated, time: .omitted))")
    }

    /// The Apple ID wasn't known yet when AltLoad was listed.
    func fillInOwnAppleID() {
        guard let index = apps.firstIndex(where: { SelfApp.isSelf($0.bundleID) && $0.appleID == nil }), !AppleIDStore.email.isEmpty else { return }
        apps[index].appleID = AppleIDStore.email
        save()
    }

    // MARK: - Reminder

    /// After the reminder's settings changed.
    func rescheduleReminders() {
        apps.forEach(scheduleExpiryReminder)
    }

    private func reminderID(_ app: InstalledApp) -> String {
        "altload.expiry.\(app.store?.base.rawValue ?? app.bundleID)"
    }

    private func scheduleExpiryReminder(for app: InstalledApp) {
        let center = UNUserNotificationCenter.current()
        // "altload.expiry" was AltLoad 1.0's single AltStore reminder.
        center.removePendingNotificationRequests(withIdentifiers: ["altload.expiry", reminderID(app)])
        guard ExpiryReminder.isOn, !isDeactivated(app), let expiration = app.expiration, let fireDate = ExpiryReminder.date(for: app) else { return }

        let identifier = reminderID(app)
        let refreshesItself = AutoRefresh.shared.enabled
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            // The name is in the text, since iOS cuts a long title off before the date (#66).
            content.title = String(localized: "Expiry reminders")
            let expires = String(localized: "\(app.name) expires \(expiration.formatted(date: .abbreviated, time: .omitted))")
            let days = Int((expiration.timeIntervalSince(fireDate) / (24 * 60 * 60)).rounded())
            let left = days == 1 ? String(localized: "1 day left") : String(localized: "\(days) days left")
            content.body = "\(expires) · \(left)\n" + (refreshesItself
                ? String(localized: "AltLoad will try to refresh it by itself. If it can't, open AltLoad and tap Refresh.")
                : String(localized: "Open AltLoad and tap Refresh to keep it working."))
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let request = UNNotificationRequest(
                identifier: identifier,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            UNUserNotificationCenter.current().add(request)
        }
    }
}

private let installProgressCallback: AltLoadProgressCb = { ctx, stage, fraction in
    guard let ctx, let stage else { return }
    let controller = Unmanaged<InstallController>.fromOpaque(ctx).takeUnretainedValue()
    let text = String(cString: stage)
    DispatchQueue.main.async {
        controller.updateProgress(text, fraction)
    }
}

private let installPromptCallback: AltLoadPromptCb = { ctx, kind, json in
    guard let ctx, let json else { return }
    let controller = Unmanaged<InstallController>.fromOpaque(ctx).takeUnretainedValue()
    let data = Data(String(cString: json).utf8)
    DispatchQueue.main.async {
        controller.presentPrompt(kind: kind, json: data)
    }
}

private func string(_ ptr: UnsafeMutablePointer<CChar>?) -> String {
    guard let ptr else { return "" }
    return String(cString: ptr)
}

extension Data {
    /// Bytes from a hex string; nil if it isn't hex.
    init?(hex: String) {
        guard hex.count % 2 == 0 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
