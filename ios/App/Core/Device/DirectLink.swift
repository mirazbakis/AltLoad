import Foundation

/// Reaching this iPhone without a VPN. It takes a pairing file made with a computer (one
/// with a lockdown record) and Wi-Fi or Personal Hotspot; the core does the connecting
/// (core/src/install/direct.rs). An iPhone that paired itself on iOS 27 has no such
/// record, so there the VPN stays needed.
@MainActor
enum DirectLink {
    /// The addresses this iPhone had when it last didn't work. Another network is another try.
    private static var failedOn: Set<String>?
    private static var checked: (file: URL, date: Date?, has: Bool)?

    static var isPossible: Bool {
        guard NetworkStatus.hasLocalNetwork, let pairing = PairingStore.shared.selfPairing, hasLockdownRecord(pairing.fileURL) else { return false }
        return failedOn != NetworkStatus.ownAddresses
    }

    static func noteFailure() {
        failedOn = NetworkStatus.ownAddresses
        AppLog.shared.info(.vpn, "Couldn't connect without the VPN, so it's needed on this network")
    }

    private static func hasLockdownRecord(_ file: URL) -> Bool {
        let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        if let checked, checked.file == file, checked.date == date { return checked.has }
        let keys = ["DeviceCertificate", "HostCertificate", "HostPrivateKey", "RootCertificate", "HostID", "SystemBUID"]
        let record = (try? Data(contentsOf: file)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        let has = record.map { found in keys.allSatisfy { found[$0] != nil } } ?? false
        checked = (file, date, has)
        return has
    }
}

extension LoopbackVPN {
    /// Whether AltLoad can try to connect to this iPhone right now.
    @MainActor
    static var canReachDevice: Bool { isActive || DirectLink.isPossible || RouterLoopback.isPossible }
}
