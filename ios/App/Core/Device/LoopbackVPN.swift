import AltLoadFFI
import Darwin
import Foundation
import UIKit

/// The loopback VPN that lets AltLoad reach this iPhone like a computer would.
///
/// An app can't connect to its own iPhone's device services: iOS delivers that
/// over loopback, and remotepairingd doesn't take it as another machine. So
/// 10.7.0.1 is routed into a tunnel that sends each packet back with source and
/// destination swapped, and the connection arrives from an "external" host.
///
/// The tunnel is the "AltLoad" tunnel in the WireGuard app (App Store). Its other
/// end is AltLoad itself: the Rust core answers WireGuard on 127.0.0.1
/// (`core/src/loopback.rs`), so nothing leaves the phone. LocalDevVPN did the same
/// job until it left the App Store; it still works for people who have it.
enum LoopbackVPN {
    static let wireGuardAppStoreURL = URL(string: "https://apps.apple.com/app/wireguard/id1441195209")!
    static let defaultTargetIP = "10.7.0.1"
    // remotepairingd's port isn't fixed; RemotePairingPort looks it up.

    /// The name of the optional shortcut that switches the tunnel on (Shortcuts' "Set VPN").
    static let shortcutName = "AltLoad VPN"

    static var targetIP: String {
        get {
            let stored = UserDefaults.standard.string(forKey: "vpn.targetIP")?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (stored?.isEmpty == false) ? stored! : defaultTargetIP
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == defaultTargetIP {
                UserDefaults.standard.removeObject(forKey: "vpn.targetIP")
            } else {
                UserDefaults.standard.set(trimmed, forKey: "vpn.targetIP")
            }
        }
    }

    // MARK: - AltLoad's end of the tunnel

    /// Starts AltLoad's end of the WireGuard tunnel. Cheap; called at launch, when
    /// AltLoad comes to the front, and by the core before every connection.
    static func startResponder() {
        if altload_loopback_start() != 0 {
            let error = takeString(altload_loopback_error())
            AppLog.shared.info(.vpn, "AltLoad's tunnel end couldn't start: \(error)")
        }
    }

    /// The WireGuard config, written to a file the share sheet can hand to WireGuard.
    static var configFileURL: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AltLoad.conf")
        let text = takeString(altload_loopback_config())
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func takeString(_ pointer: UnsafeMutablePointer<CChar>?) -> String {
        guard let pointer else { return "" }
        defer { altload_string_free(pointer) }
        return String(cString: pointer)
    }

    // MARK: - State

    /// LocalDevVPN, for people who installed it before it left the App Store.
    @MainActor
    static var hasLocalDevVPN: Bool {
        UIApplication.shared.canOpenURL(URL(string: "localdevvpn://")!)
    }

    /// Set once the VPN has been seen on, so buttons say "Turn On" instead of "Set Up".
    static var wasSetUp: Bool {
        get { UserDefaults.standard.bool(forKey: "vpn.seenActive") }
        set { UserDefaults.standard.set(newValue, forKey: "vpn.seenActive") }
    }

    /// The user made the "AltLoad VPN" shortcut, so AltLoad can switch the tunnel on itself.
    static var usesShortcut: Bool {
        get { UserDefaults.standard.bool(forKey: "vpn.useShortcut") }
        set { UserDefaults.standard.set(newValue, forKey: "vpn.useShortcut") }
    }

    /// True when a VPN interface (utun*) holds an address in the same /16 as the
    /// target (the AltLoad tunnel: interface 10.7.1.1, peer 10.7.0.1).
    static var isActive: Bool {
        let prefix = targetIP.split(separator: ".").prefix(2).joined(separator: ".") + "."
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return false }
        defer { freeifaddrs(head) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("utun"),
                  let addr = entry.pointee.ifa_addr,
                  addr.pointee.sa_family == sa_family_t(AF_INET),
                  (entry.pointee.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0,
               String(cString: host).hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    /// "Turn On VPN" once it has been set up, "Set Up VPN" before.
    @MainActor
    static var actionTitle: String {
        (wasSetUp || hasLocalDevVPN) ? String(localized: "Turn On VPN") : String(localized: "Set Up VPN")
    }

    // MARK: - Turning it on

    /// Switches the tunnel on where AltLoad can, or shows how. iOS doesn't let one
    /// app switch another app's VPN, so AltLoad goes through the user's
    /// "AltLoad VPN" shortcut when they made one, or LocalDevVPN's link.
    @MainActor
    static func turnOn() {
        startResponder()
        if usesShortcut, let url = shortcutURL {
            AppLog.shared.info(.vpn, "Running the \(shortcutName) shortcut to turn the VPN on")
            UIApplication.shared.open(url)
        } else if !wasSetUp, hasLocalDevVPN {
            AppLog.shared.info(.vpn, "Opening LocalDevVPN to turn it on")
            UIApplication.shared.open(URL(string: "localdevvpn://enable?scheme=altload")!)
        } else {
            VPNGuide.shared.isPresented = true
        }
    }

    /// Runs the shortcut and comes back: altload://vpn-on, or altload://vpn-shortcut-missing.
    private static var shortcutURL: URL? {
        var c = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        c.queryItems = [
            URLQueryItem(name: "name", value: shortcutName),
            URLQueryItem(name: "x-success", value: "altload://vpn-on"),
            URLQueryItem(name: "x-cancel", value: "altload://vpn-on"),
            URLQueryItem(name: "x-error", value: "altload://vpn-shortcut-missing"),
        ]
        return c.url
    }

    /// Handles altload://vpn-on and altload://vpn-shortcut-missing. True when it was one.
    @MainActor
    static func handle(_ url: URL) -> Bool {
        switch url.host() {
        case "vpn-on":
            return true
        case "vpn-shortcut-missing":
            AppLog.shared.info(.vpn, "The \(shortcutName) shortcut didn't run")
            usesShortcut = false
            VPNGuide.shared.isPresented = true
            return true
        default:
            return false
        }
    }

    @MainActor private static var lastLogged: Bool?

    /// Writes the VPN state to the log when it changed since last time.
    @MainActor
    static func logState() {
        let active = isActive
        if active { wasSetUp = true }
        guard active != lastLogged else { return }
        lastLogged = active
        AppLog.shared.info(.vpn, active ? "VPN is on (target \(targetIP))" : "VPN is off")
    }
}

/// Whether the VPN setup guide is showing; any screen can open it.
@MainActor
final class VPNGuide: ObservableObject {
    static let shared = VPNGuide()
    @Published var isPresented = false
}
