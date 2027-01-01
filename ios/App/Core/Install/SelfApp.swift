import CryptoKit
import Foundation
import UIKit

/// This copy of AltLoad, as its own provisioning profile describes it.
struct SelfApp {
    let bundleID: String
    let version: String
    let teamID: String
    let teamName: String?
    let signedAt: Date?
    let expiration: Date
    let certificates: [Data]

    /// Nil unless an Apple ID signed it. The copies from altload.org have a certificate of
    /// their own, and AltLoad can't renew that.
    static let current: SelfApp? = {
        guard let id = Bundle.main.bundleIdentifier,
              let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return SelfApp(profile: data, bundleID: id,
                       version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
    }()

    init?(profile: Data, bundleID: String, version: String) {
        guard let start = profile.range(of: Data("<?xml".utf8)), let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let team = (plist["TeamIdentifier"] as? [String])?.first,
              let expiration = plist["ExpirationDate"] as? Date,
              (plist["Entitlements"] as? [String: Any])?["get-task-allow"] as? Bool == true,
              plist["ProvisionsAllDevices"] as? Bool != true,
              // Signing adds the team's ID. Without it (from Xcode), a refresh would install a second AltLoad.
              bundleID == "\(StoreApp.altload.bundleIdentifier).\(team)" else { return nil }
        self.bundleID = bundleID
        self.version = version
        self.teamID = team
        self.teamName = plist["TeamName"] as? String
        self.signedAt = plist["CreationDate"] as? Date
        self.expiration = expiration
        self.certificates = plist["DeveloperCertificates"] as? [Data] ?? []
    }

    static func isSelf(_ bundleID: String?) -> Bool { bundleID != nil && bundleID == Bundle.main.bundleIdentifier }

    /// Goes to the Home Screen. iOS can't replace an app that's in front.
    @MainActor
    static func stepAside() {
        guard UIApplication.shared.applicationState != .background else { return }
        UIApplication.shared.perform(NSSelectorFromString("suspend"))
    }
}

/// What one copy of AltLoad leaves for the one it installs, so there's nothing to set up
/// again: its settings, its list of apps and this iPhone's pairing file. The Apple ID and the
/// certificate come from the core (signin.rs).
@MainActor
enum SelfHandover {
    private static let settingsFile = "altload-handover.plist"

    static func give(to bundleID: String, pairing: URL) async throws {
        try await PairingDestination.place(pairing, in: bundleID)
        let backup = try Backup.make()
        defer { try? FileManager.default.removeItem(at: backup) }
        try await DeviceOps.placeFile(backup, in: bundleID, as: "Documents/\(settingsFile)")
    }

    /// Call before anything reads the settings. What's already here stays.
    static func take() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let settings = documents.appendingPathComponent(settingsFile)
        if FileManager.default.fileExists(atPath: settings.path) {
            defer { try? FileManager.default.removeItem(at: settings) }
            if !UserDefaults.standard.bool(forKey: "welcome.seen"), let contents = try? Backup.read(settings) {
                try? Backup.restore(contents, withApps: true)
                UserDefaults.standard.set(true, forKey: "welcome.seen")
                AppLog.shared.info(.app, "Took over the settings of the AltLoad that installed this one")
            }
        }
        let pairing = documents.appendingPathComponent(PairingPaths.fileName)
        if FileManager.default.fileExists(atPath: pairing.path), PairingStore.shared.selfPairing == nil,
           (try? PairingStore.shared.importForThisDevice(at: pairing)) != nil {
            try? FileManager.default.removeItem(at: pairing)
            AppLog.shared.info(.pairing, "Took over the pairing file")
        }
    }
}

extension AppleIDStore {
    /// Whether AltLoad has a key to sign with for this Apple ID. The core names it
    /// (borrowed.rs and storage.rs).
    static func hasSigningKey(for account: String) -> Bool {
        let name = SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/signing", isDirectory: true)
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(name)_key").path)
    }
}
