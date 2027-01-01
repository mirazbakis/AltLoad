import Foundation

/// A router set up at home to send 10.7.0.1 back to the iPhone does the tunnel's job, so no
/// VPN has to be on. Only on the network where the user turned this on: anywhere else, that
/// address could be someone else's device.
enum RouterLoopback {
    private static let key = "vpn.routerNetwork"

    /// The Wi-Fi network it was turned on for, as the iPhone's address without its last part.
    static var network: String? { UserDefaults.standard.string(forKey: key) }
    static var isPossible: Bool { network != nil && network == current }

    private static var current: String? {
        NetworkStatus.interfaces.first { $0.name == "en0" && $0.address.split(separator: ".").count == 4 }
            .map { $0.address.split(separator: ".").prefix(3).joined(separator: ".") }
    }

    enum Problem: LocalizedError {
        case vpnOn, noWiFi, noAnswer

        var errorDescription: String? {
            switch self {
            case .vpnOn: String(localized: "Turn the VPN off first, so AltLoad can check the router alone.")
            case .noWiFi: String(localized: "Join your home Wi-Fi first.")
            case .noAnswer: String(localized: "This Wi-Fi doesn't send \(LoopbackVPN.targetIP) back to the iPhone. The router needs a rule for that.")
            }
        }
    }

    static func turnOn() async throws {
        guard !LoopbackVPN.isActive else { throw Problem.vpnOn }
        guard let current else { throw Problem.noWiFi }
        guard await LoopbackCheck.comesBack() else { throw Problem.noAnswer }
        UserDefaults.standard.set(current, forKey: key)
        AppLog.shared.info(.vpn, "The router sends \(LoopbackVPN.targetIP) back: no VPN needed on this Wi-Fi")
    }

    static func turnOff() { UserDefaults.standard.removeObject(forKey: key) }
}
