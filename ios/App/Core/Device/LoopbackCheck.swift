import AltLoadFFI
import Darwin
import Foundation

/// Sends a connection through the tunnel and back to AltLoad, to tell whether the
/// loopback works, who answers it, and what to do when it doesn't.
enum LoopbackCheck {
    enum Result: Equatable {
        /// `byAltLoad` is false when another app answers, which works just as well.
        case works(byAltLoad: Bool)
        case vpnOff
        /// On, but nothing came back. `reason` is why AltLoad can't answer, if it can't.
        case noAnswer(reason: String)

        var isGood: Bool { if case .works = self { true } else { false } }

        var title: String {
            switch self {
            case .works: String(localized: "The loopback works")
            case .vpnOff: String(localized: "The VPN is off")
            case .noAnswer: String(localized: "The VPN is on, but nothing answers")
            }
        }

        var detail: String {
            switch self {
            case .works(byAltLoad: true):
                String(localized: "AltLoad answers the tunnel. Apps can be installed and refreshed.")
            case .works(byAltLoad: false):
                String(localized: "Another app answers the tunnel right now, such as SideStore or LocalDevVPN. That works for AltLoad too.")
            case .vpnOff:
                String(localized: "Turn on the AltLoad tunnel in WireGuard. iOS allows one VPN at a time, so another one switches it off.")
            case .noAnswer(let reason) where !reason.isEmpty:
                String(localized: "Another app holds the tunnel without answering. Close SideStore and other apps that use it in the app switcher, then check again.")
            case .noAnswer:
                String(localized: "The tunnel in WireGuard may be an old or changed one. Delete it there, add it again with Set Up VPN, then check again.")
            }
        }
    }

    /// Whether a connection to the tunnel's address arrives back here, whoever sends it back.
    static func comesBack() async -> Bool {
        let host = LoopbackVPN.targetIP
        return await Task.detached { roundTrip(host) }.value
    }

    static func run() async -> Result {
        guard LoopbackVPN.isActive else { return log(.vpnOff) }
        LoopbackVPN.startResponder()
        let host = LoopbackVPN.targetIP
        let before = altload_loopback_last_packet()
        // The first packet also has to set the tunnel up, so one miss isn't an answer.
        for _ in 0..<3 {
            if await Task.detached(operation: { roundTrip(host) }).value {
                // Seconds, so a packet in this same second counts as AltLoad's as well.
                let last = altload_loopback_last_packet()
                let recent = last > before || (last > 0 && Date().timeIntervalSince1970 - Double(last) < 3)
                return log(.works(byAltLoad: altload_loopback_is_running() && recent))
            }
        }
        let error = altload_loopback_error()
        let reason = error.map { String(cString: $0) } ?? ""
        if let error { altload_string_free(error) }
        return log(.noAnswer(reason: altload_loopback_is_running() ? "" : (reason.isEmpty ? "not running" : reason)))
    }

    private static func log(_ result: Result) -> Result {
        AppLog.shared.info(.vpn, "Loopback check: \(result)")
        return result
    }

    /// Listens on a free port and connects to it at `host`. Only a tunnel that sends
    /// packets back makes the connection arrive, and then it comes from `host`.
    private static func roundTrip(_ host: String) -> Bool {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        let client = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(server); close(client) }
        guard server >= 0, client >= 0 else { return false }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = INADDR_ANY
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        func with(_ body: (UnsafeMutablePointer<sockaddr>) -> Int32) -> Int32 {
            withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, body) }
        }
        guard with({ bind(server, $0, size) }) == 0, listen(server, 1) == 0,
              with({ getsockname(server, $0, &size) }) == 0 else { return false }

        guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return false }
        let wanted = address.sin_addr.s_addr
        _ = fcntl(client, F_SETFL, O_NONBLOCK)
        guard with({ connect(client, $0, size) }) == 0 || errno == EINPROGRESS else { return false }

        var waiting = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
        guard poll(&waiting, 1, 2500) == 1 else { return false }
        let arrived = with { accept(server, $0, &size) }
        guard arrived >= 0 else { return false }
        close(arrived)
        return address.sin_addr.s_addr == wanted
    }
}
