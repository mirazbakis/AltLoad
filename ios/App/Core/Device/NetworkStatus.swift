import Darwin
import Foundation

/// What this iPhone is connected with. Pairing normally announces itself on Wi-Fi;
/// without it, AltLoad talks to this iPhone's own Bonjour responder instead.
enum NetworkStatus {
    /// True when Wi-Fi (or another local network, such as a hotspot) has an IPv4 address.
    static var hasLocalNetwork: Bool {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return true }
        defer { freeifaddrs(head) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge"),
                  let addr = entry.pointee.ifa_addr,
                  addr.pointee.sa_family == sa_family_t(AF_INET),
                  (entry.pointee.ifa_flags & UInt32(IFF_UP)) != 0 else { continue }
            return true
        }
        return false
    }
}
