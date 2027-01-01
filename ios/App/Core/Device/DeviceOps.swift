import AltLoadFFI
import Foundation

/// Runs one device operation (install an app, manage provisioning profiles,
/// list apps, copy a file into an app) through the the loopback VPN tunnel, with no
/// Apple ID involved. Backs the on-device AltServer and Tools (Pairing File to Apps,
/// JIT, Location). Operations run one at a time, except a location session, which
/// holds its tunnel open and so runs on its own queue.
enum DeviceOps {
    enum OpError: LocalizedError {
        case noPairing
        case vpnOff
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .noPairing: String(localized: "There's no pairing file for this iPhone yet. Create one in Tools › Pair.")
            case .vpnOff: String(localized: "The VPN is off. Turn on AltLoad in WireGuard so AltLoad can reach this iPhone.")
            case .failed(let message): message
            }
        }
    }

    static let queue = DispatchQueue(label: "altload.device-ops", qos: .userInitiated)
    static let longRunningQueue = DispatchQueue(label: "altload.device-ops.long", qos: .userInitiated)

    /// `progress(stage, fraction)`; fraction is nil when indeterminate. Called on the main actor.
    @discardableResult
    static func run(
        _ request: [String: Any],
        on queue: DispatchQueue = DeviceOps.queue,
        interactive: Bool = true,
        progress: @escaping @MainActor (String, Double?) -> Void = { _, _ in }
    ) async throws -> Any {
        let pairingPath: String? = await MainActor.run { PairingStore.shared.selfPairing?.fileURL.path }
        guard let pairingPath else { throw OpError.noPairing }
        guard await LoopbackVPN.canReachDevice else { throw OpError.vpnOff }
        try await MobileDataLink.shared.ensure(pairingPath: pairingPath, interactive: interactive)

        let endpoints = await RemotePairingPort.endpoints()
        // Never take AltLoad's own provisioning profile off the device: AltStore's
        // list of active apps doesn't include it, and AltLoad would stop opening.
        var request = request
        request["protect"] = [Bundle.main.bundleIdentifier].compactMap { $0 }
        let json = String(data: try JSONSerialization.data(withJSONObject: request), encoding: .utf8) ?? "{}"
        let box = ProgressBox(progress)

        let (code, output): (Int32, String) = await withCheckedContinuation { continuation in
            queue.async {
                var owned: [UnsafeMutablePointer<CChar>] = []
                func c(_ s: String) -> UnsafePointer<CChar>? {
                    guard let p = strdup(s) else { return nil }
                    owned.append(p)
                    return UnsafePointer(p)
                }
                let endpointBuffer = endpoints.cArray(c)
                defer { endpointBuffer.deallocate() }
                var out: UnsafeMutablePointer<CChar>?
                var config = AltLoadInstallConfig(
                    apple_id: nil, password: nil, anisette_url: nil,
                    pairing_file_path: c(pairingPath),
                    host_name: c("AltLoad"),
                    endpoints: UnsafePointer(endpointBuffer),
                    endpoint_count: endpoints.count,
                    ipa_path: nil, device_name: nil, machine_name: nil, server_id: nil,
                    capabilities: nil, extensions_mode: 0)
                let ctx = Unmanaged.passUnretained(box).toOpaque()
                let rc = altload_device_run(&config, json, deviceProgressCallback, ctx, &out)
                let text = out.map { String(cString: $0) } ?? ""
                if let out { altload_string_free(out) }
                owned.forEach { free($0) }
                continuation.resume(returning: (rc, text))
            }
        }
        withExtendedLifetime(box) {}

        guard code == 0 else {
            if !LoopbackVPN.isActive, output.contains("Couldn't open a tunnel") {
                await DirectLink.noteFailure()
                throw OpError.vpnOff
            }
            throw OpError.failed(output.isEmpty ? String(localized: "The device operation failed (code \(code)).") : output)
        }
        return (try? JSONSerialization.jsonObject(with: Data(output.utf8), options: [.fragmentsAllowed])) ?? [:]
    }

    // MARK: - Convenience

    struct DeviceApp: Identifiable, Hashable {
        let bundleID: String
        let name: String
        let version: String
        let fileSharing: Bool
        let debuggable: Bool
        /// When its provisioning profile runs out, if one is on the device.
        var expires: Date? = nil
        var id: String { bundleID }
    }

    static func listApps(interactive: Bool = true, progress: @escaping @MainActor (String, Double?) -> Void = { _, _ in }) async throws -> [DeviceApp] {
        let result = try await run(["op": "list_apps"], interactive: interactive, progress: progress)
        let rows = result as? [[String: Any]] ?? []
        return rows.map {
            DeviceApp(
                bundleID: $0["bundleId"] as? String ?? "",
                name: ($0["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? ($0["bundleId"] as? String ?? "App"),
                version: $0["version"] as? String ?? "",
                fileSharing: $0["fileSharing"] as? Bool ?? false,
                debuggable: $0["debuggable"] as? Bool ?? false,
                expires: ($0["expires"] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil })
        }
    }

    /// An app inside LiveContainer, in its Documents/Applications.
    struct ContainedApp: Identifiable, Hashable {
        /// The LiveContainer it's in.
        let host: String
        let folder: String
        let name: String
        let bundleID: String
        var id: String { "\(host)/\(folder)" }
        /// What LiveContainer opens it with instead of showing its own screen.
        var launchArguments: [String] { ["-selected", folder] }
    }

    static func liveContainerApps(in host: String) async throws -> [ContainedApp] {
        let rows = try await run(["op": "live_container_apps", "bundleId": host]) as? [[String: Any]] ?? []
        return rows.compactMap { row in
            guard let folder = row["folder"] as? String else { return nil }
            return ContainedApp(host: host, folder: folder, name: row["name"] as? String ?? folder, bundleID: row["bundleId"] as? String ?? "")
        }
    }

    /// Copies a local file into an installed app's container at `name`
    /// (e.g. "Documents/PairingFile_RemoteRP.plist").
    static func placeFile(_ source: URL, in bundleID: String, as name: String,
                          progress: @escaping @MainActor (String, Double?) -> Void = { _, _ in }) async throws {
        try await run(["op": "place_file", "bundleId": bundleID, "source": source.path, "name": name], progress: progress)
    }
}

extension DeviceOps {
    /// Sets keys in a plist inside an app's container and keeps the rest of it. `fix` is
    /// only set over client info Apple turns away; the result says whether it was.
    @discardableResult
    static func mergePreferences(_ values: [String: Any], fix: [String: Any] = [:], in bundleID: String, at path: String,
                                 interactive: Bool = true) async throws -> Bool {
        let result = try await run(["op": "merge_plist", "bundleId": bundleID, "name": path, "values": values, "fix": fix],
                                   interactive: interactive)
        return (result as? [String: Any])?["fixed"] as? Bool ?? false
    }

    enum DeveloperModeAction: String { case status, reveal, enable }

    /// Asks about Developer Mode, shows its switch in iOS Settings, or turns it on, which
    /// restarts the iPhone. Returns whether it was already on.
    @discardableResult
    static func developerMode(_ action: DeveloperModeAction, interactive: Bool = true) async throws -> Bool {
        let result = try await run(["op": "developer_mode", "action": action.rawValue], interactive: interactive)
        guard let on = (result as? [String: Any])?["on"] as? Bool else { throw CocoaError(.propertyListReadCorrupt) }
        AppLog.shared.info(.vpn, "Developer Mode (\(action.rawValue)): \(on ? "already on" : "off")")
        return on
    }

    /// This iPhone's UDID, as it reports it over the tunnel.
    static func deviceUDID() async throws -> String {
        let result = try await run(["op": "device_udid"])
        guard let udid = (result as? [String: Any])?["udid"] as? String, !udid.isEmpty else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return udid
    }
}

/// Where each kind of app looks for its pairing file.
enum PairingDestination {
    /// StikDebug and other idevice-based apps use rp_pairing_file.plist.
    static let idevice = "Documents/\(PairingPaths.fileName)"

    /// SideStore's home inside the app's container: the root, or the folder
    /// LiveContainer gives its built-in SideStore. Nil for any other app.
    private static func sideStoreHome(for bundleID: String) -> String? {
        let id = bundleID.lowercased()
        if id.hasPrefix("com.kdt.livecontainer") { return "Documents/SideStore/" }
        if id.hasPrefix("com.mirazbakis.catalyst") || id.hasPrefix("com.sidestore.sidestore") { return "" }
        return nil
    }

    /// StikDebug (and StosDebug) read pairingFile.plist, and delete the other name unread.
    private static func isStikDebug(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        // Others that read it under the same name.
        if ["antrag", "protokolle", "feather", "sparsebox", "enswilde", "reynard", "ksign"].contains(where: id.contains) { return true }
        return id.contains("stikdebug") || id.contains("stikjit") || id.contains("stosdebug") || id.hasPrefix("com.stik.")
    }

    private static func isHusk(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        return id == "com.husk.app" || id.hasPrefix("com.husk.app.")
    }

    /// AltStore and AltStore Beta, under whatever bundle ID signing gave them.
    private static func isAltStore(_ bundleID: String) -> Bool {
        let store = StoreApp.matching(bundleID: bundleID)
        return store == .altstore || store == .altstoreBeta
    }

    /// AltStore 2.3.1 and later import this file when the user sets up Remote
    /// AltServer, and from then on install and refresh apps without an AltServer.
    static let altStorePath = "Documents/ALTPairingFile.plist"

    static func placesAutomatically(_ bundleID: String) -> Bool {
        sideStoreHome(for: bundleID) != nil || isHusk(bundleID) || isAltStore(bundleID)
    }

    /// Gives an app the pairing file, with the UDID in it, so it doesn't ask on launch.
    /// `stikJIT` is for an app known to keep it where Husk does, whatever its bundle ID.
    static func place(_ pairing: URL, in bundleID: String, stikJIT: Bool = false) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var record = try record(in: Data(contentsOf: pairing))
        if (record["UDID"] as? String)?.isEmpty != false, let udid = try? await DeviceOps.deviceUDID() {
            record["UDID"] = udid
        }
        func put(_ record: [String: Any], as path: String) async throws {
            let file = folder.appendingPathComponent(UUID().uuidString)
            try xml(record).write(to: file)
            try await DeviceOps.placeFile(file, in: bundleID, as: path)
        }

        if isAltStore(bundleID) {
            // AltStore connects with a Remote Pairing record (identifier and keys) and
            // treats a file that also has lockdown keys differently, so it gets only those.
            let remote = record.filter { remoteKeys.contains($0.key) }
            try await put(remote["private_key"] != nil ? remote : record, as: altStorePath)
            return
        }

        guard let home = sideStoreHome(for: bundleID) else {
            // ARMSX3 reads only a Remote Pairing record.
            if bundleID.lowercased().contains("armsx") {
                let remote = record.filter { remoteKeys.contains($0.key) }
                try await put(remote["private_key"] != nil ? remote : record, as: "Documents/pairingFile.plist")
                return
            }
            try await put(record, as: isHusk(bundleID) || stikJIT ? "Documents/StikJIT/pairingFile.plist"
                          : bundleID.lowercased().contains("byetunes") ? "Documents/pairing file/pairingFile.plist"
                          : isStikDebug(bundleID) ? "Documents/pairingFile.plist" : idevice)
            return
        }

        // Stable builds read this one file, whatever it holds.
        try await put(record, as: home + "Documents/ALTPairingFile.mobiledevicepairing")

        // Newer builds keep one file per protocol and refuse a file with both. They
        // ignore those files until the two settings are saved, as their own import does.
        // Older builds don't need any of this, so it can't fail the placement.
        let lockdown = record.filter { !remoteKeys.contains($0.key) }
        var remote = record.filter { remoteKeys.contains($0.key) }
        remote["UDID"] = record["UDID"]
        let hasLockdown = requiredLockdownKeys.allSatisfy { lockdown[$0] != nil }
        let hasRemote = ["private_key", "public_key", "identifier"].allSatisfy { remote[$0] != nil }
        guard hasLockdown || hasRemote else { return }
        do {
            if hasLockdown { try await put(lockdown, as: home + "Documents/PairingFile_Lockdown.plist") }
            if hasRemote { try await put(remote, as: home + "Documents/PairingFile_RemoteRP.plist") }
            let fixed = try await DeviceOps.mergePreferences(
                ["isPairingReset": false, "activePairingProtocol": hasLockdown ? "lockdown" : "rppairing"],
                fix: await signInSettings(),
                in: bundleID, at: sideStorePreferences(home, bundleID))
            if fixed { try await placeSignInConfig(home, bundleID) }
        } catch {
            AppLog.shared.error(.install, "Couldn't save SideStore's settings: \(error.localizedDescription)")
        }
    }

    /// SideStore's settings file is named after the signed bundle ID, except inside LiveContainer.
    private static func sideStorePreferences(_ home: String, _ bundleID: String) -> String {
        home + "Library/Preferences/" + (home.isEmpty ? "\(bundleID).plist" : "com.SideStore.SideStore.plist")
    }

    // MARK: SideStore's sign-in

    static func isSideStore(_ bundleID: String) -> Bool { sideStoreHome(for: bundleID) != nil }

    /// Since 20 November 2026 Apple answers HTTP 503 to SideStore's own client info, which
    /// calls the Mac's system "macOS", and turns down the identities it makes on the
    /// device. A current Mac spelled
    /// "Mac OS X" gets through, and isn't refused later the way the servers' 10.12 one is.
    static let clientInfo = "<MacBookPro13,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>"
    static let userAgent = "akd/1.0 CFNetwork/811.5.4 Darwin/16.7.0"

    /// Apple refuses most identities made without one, and every sign-in with the one all
    /// sideloaders used to share. So this iPhone's SideStore gets one of its own and keeps it.
    private static var serialNumber: String {
        let key = "sideStore.serialNumber"
        if let saved = UserDefaults.standard.string(forKey: key) { return saved }
        let made = String((0..<10).compactMap { _ in "0123456789CDFGHJKLMNPQRTVWXY".randomElement() })
        UserDefaults.standard.set(made, forKey: key)
        return made
    }

    private static func signInSettings() async -> [String: Any] {
        [
            "customAnisetteClientInfo": clientInfo,
            "customAnisetteUserAgent": userAgent,
            "customAnisetteSerialNumber": serialNumber,
            "useOnDeviceAnisette": false,
            "menuAnisetteURL": await AnisetteServers.serverForSideStore(),
        ]
    }

    /// SideStore reads this file when its settings have no client info. Unlike the
    /// settings, iOS keeps no cached copy of it.
    private static func placeSignInConfig(_ home: String, _ bundleID: String) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try JSONSerialization.data(withJSONObject: ["clientInfo": clientInfo, "userAgent": userAgent, "customSerialNumber": serialNumber]).write(to: file)
        try await DeviceOps.placeFile(file, in: bundleID, as: home + "Library/anisette-config.json")
    }

    /// Gives an installed SideStore the sign-in settings Apple accepts.
    static func fixSignIn(in bundleID: String, interactive: Bool = true) async throws {
        guard let home = sideStoreHome(for: bundleID) else { return }
        AppLog.shared.info(.install, "Fixing SideStore's sign-in settings in \(bundleID)")
        try await DeviceOps.mergePreferences(await signInSettings(), in: bundleID,
                                             at: sideStorePreferences(home, bundleID), interactive: interactive)
        try await placeSignInConfig(home, bundleID)
    }

    /// What to do after `fixSignIn`.
    static var fixSignInNote: String {
        String(localized: "Close SideStore in the app switcher, open it again and sign in. If it still shows the old error, restart your iPhone. If it then says -22410 or -45061, open SideStore's Settings › User Customizations, tap Reset adi.pb with Keep header customizations on, and sign in once more.")
    }

    private static let remoteKeys: Set<String> = ["private_key", "public_key", "identifier", "alt_irk"]
    private static let requiredLockdownKeys = [
        "WiFiMACAddress", "SystemBUID", "RootPrivateKey", "HostPrivateKey", "HostID",
        "RootCertificate", "UDID", "EscrowBag", "HostCertificate", "DeviceCertificate"
    ]

    private static func record(in data: Data) throws -> [String: Any] {
        guard let file = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return file
    }

    /// XML, because SideStore reads the file as a string.
    private static func xml(_ record: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: record, format: .xml, options: 0)
    }
}

private final class ProgressBox: @unchecked Sendable {
    let handler: @MainActor (String, Double?) -> Void
    init(_ handler: @escaping @MainActor (String, Double?) -> Void) { self.handler = handler }
}

private let deviceProgressCallback: AltLoadProgressCb = { ctx, stage, fraction in
    guard let ctx, let stage else { return }
    let box = Unmanaged<ProgressBox>.fromOpaque(ctx).takeUnretainedValue()
    let text = String(cString: stage)
    let value: Double? = fraction < 0 ? nil : fraction
    DispatchQueue.main.async {
        MainActor.assumeIsolated { box.handler(text, value) }
    }
}
