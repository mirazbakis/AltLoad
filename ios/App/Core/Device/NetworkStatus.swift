import Darwin
import Foundation
import Network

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
            // 169.254.x.x is an address a network link gives itself when nothing hands
            // one out, such as the link to a Mac. It isn't a network to pair or connect on.
            let ip = UnsafeRawPointer(addr).loadUnaligned(as: sockaddr_in.self).sin_addr.s_addr
            if UInt32(bigEndian: ip) >> 16 == 0xA9FE { continue }
            return true
        }
        return false
    }

    /// This iPhone's own IPv4 addresses, loopback included.
    static var ownAddresses: Set<String> {
        var result: Set<String> = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return result }
        defer { freeifaddrs(head) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                result.insert(String(cString: host))
            }
        }
        return result
    }

    /// Whether a connection's other end is this iPhone itself: loopback, or one of its
    /// own addresses. An app here that connects to a service this iPhone advertises
    /// comes from the same address it connects to. Anything unclear counts as outside.
    static func isThisDevice(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return false }
        let address: Data
        switch host {
        case .ipv4(let ip): address = ip.rawValue
        // An IPv4 connection can arrive on an IPv6 socket as ::ffff:a.b.c.d.
        case .ipv6(let ip): address = ip.asIPv4?.rawValue ?? comparable(ip.rawValue)
        default: return false
        }
        if address.count == 4, address.first == 127 { return true }
        if address == IPv6Address.loopback.rawValue { return true }
        return ownRawAddresses.contains(address)
    }

    /// This iPhone's own IPv4 and IPv6 addresses as raw bytes.
    private static var ownRawAddresses: Set<Data> {
        var result: Set<Data> = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return result }
        defer { freeifaddrs(head) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr else { continue }
            switch Int32(addr.pointee.sa_family) {
            case AF_INET:
                let ip = UnsafeRawPointer(addr).loadUnaligned(as: sockaddr_in.self).sin_addr
                result.insert(withUnsafeBytes(of: ip) { Data($0) })
            case AF_INET6:
                let ip = UnsafeRawPointer(addr).loadUnaligned(as: sockaddr_in6.self).sin6_addr
                result.insert(comparable(withUnsafeBytes(of: ip) { Data($0) }))
            default:
                continue
            }
        }
        return result
    }

    /// Link-local addresses (fe80::) can carry the interface number in bytes 2 and 3,
    /// depending on who reports them, so it's cleared before comparing.
    private static func comparable(_ ipv6: Data) -> Data {
        var bytes = [UInt8](ipv6)
        if bytes.count == 16, bytes[0] == 0xfe, bytes[1] & 0xc0 == 0x80 {
            bytes[2] = 0
            bytes[3] = 0
        }
        return Data(bytes)
    }
}
