import Foundation

/// Public anisette v3 servers. AltLoad ships a built-in list and refreshes it
/// from SideStore's community list (https://servers.sidestore.io/servers.json).
struct AnisetteServer: Codable, Hashable, Identifiable {
    let name: String
    let address: String
    var id: String { address }
}

@MainActor
final class AnisetteServers: ObservableObject {
    static let shared = AnisetteServers()

    static let listURL = URL(string: "https://servers.sidestore.io/servers.json")!

    /// Stored as the anisette choice when AltLoad should pick a working server itself.
    static let automatic = "auto"

    /// Used when the live list can't be fetched. Since Apple started refusing most
    /// remote anisette on 12 October 2026, the Windows-ADI servers are the ones that
    /// still sign in, so they come first. jkcoxson's macOS-ADI server is next: when it's
    /// down, Automatic's health check skips it and the PC sign-in carries on as before.
    static let builtIn: [AnisetteServer] = [
        AnisetteServer(name: "jkcoxson (Windows ADI)", address: "https://ani.jkcoxson.com"),
        AnisetteServer(name: "jkcoxson (Mac ADI)", address: "https://mac-ani.jkcoxson.com"),
        AnisetteServer(name: "iloader", address: "https://ani.iloader.app"),
        AnisetteServer(name: "SideStore (Mac ADI)", address: "https://new.ani.sidestore.io"),
        AnisetteServer(name: "StikStore", address: "https://ani3.stikstore.app"),
        AnisetteServer(name: "SideStore (Windows ADI)", address: "https://win.ani.sidestore.io"),
        AnisetteServer(name: "SideStore", address: "https://ani.sidestore.io"),
        AnisetteServer(name: "SideStore (.app)", address: "https://ani.sidestore.app"),
        AnisetteServer(name: "SideStore (.zip)", address: "https://ani.sidestore.zip"),
        AnisetteServer(name: "SideStore (.xyz)", address: "https://ani.846969.xyz"),
        AnisetteServer(name: "nythepegasus", address: "https://ani.npeg.us"),
        AnisetteServer(name: "WE. Studio", address: "https://anisette.wedotstud.io"),
        AnisetteServer(name: "crystall1nedev", address: "https://anisette.crystall1ne.dev")
    ]

    @Published private(set) var servers: [AnisetteServer] = AnisetteServers.builtIn
    @Published private(set) var isLoading = false

    private struct Listing: Decodable {
        let servers: [AnisetteServer]
    }

    /// Merges the live list into the built-in one. HTTPS only, since sign-in headers pass through it.
    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: Self.listURL)
            let live = try JSONDecoder().decode(Listing.self, from: data).servers
                .filter { $0.address.lowercased().hasPrefix("https://") }
            var merged = Self.builtIn
            for server in live where !merged.contains(where: { $0.address == server.address }) {
                merged.append(server)
            }
            servers = merged
        } catch {
            servers = Self.builtIn
        }
    }

    func name(for address: String) -> String? {
        if address == Self.automatic { return "Automatic" }
        return servers.first { $0.address == address }?.name
    }

    /// The servers to sign in with, best first, joined by newlines for the Rust side,
    /// which moves on to the next one when Apple or a server rejects the anisette data.
    /// A server the user picked goes first; servers that don't answer are dropped.
    func signInList(preferred: String) async -> String {
        var order = servers.map(\.address)
        let pinned = preferred != Self.automatic && !preferred.isEmpty
        if pinned {
            order.removeAll { $0 == preferred }
            order.insert(preferred, at: 0)
        }
        let candidates = Array(order.prefix(8))
        let health = await withTaskGroup(of: (String, Health).self) { group in
            for address in candidates {
                group.addTask { (address, await Self.check(address)) }
            }
            var results: [String: Health] = [:]
            // The core takes four at most, so the slow ones aren't waited for.
            for await (address, found) in group {
                results[address] = found
                if results.values.filter({ $0 == .good }).count >= 4, !pinned || results[preferred] != nil { break }
            }
            group.cancelAll()
            return results
        }
        // The core corrects how the second kind describes itself, but the first needs
        // no correcting, so it goes first.
        var picked = candidates.filter { health[$0] == .good } + candidates.filter { health[$0] == .turnedAway }
        // A server the user chose is always tried, even if the check missed it.
        if pinned {
            picked.removeAll { $0 == preferred }
            picked.insert(preferred, at: 0)
        }
        if picked.isEmpty { picked = Array(candidates.prefix(3)) }
        // Problem reports need this to tell Apple's answer from the server's.
        let hosts = picked.prefix(4).map { URL(string: $0)?.host() ?? $0 }
        AppLog.shared.info(.account, "Anisette servers\(pinned ? " (picked in Settings)" : ""): \(hosts.joined(separator: ", "))")
        return picked.prefix(4).joined(separator: "\n")
    }

    /// The servers that answer, and whether Apple accepts what they say they are.
    func report() async -> [(server: AnisetteServer, accepted: Bool)] {
        let candidates = Array(servers.prefix(12))
        let health = await withTaskGroup(of: (String, Health).self) { group in
            for server in candidates {
                group.addTask { (server.address, await Self.check(server.address)) }
            }
            return await group.reduce(into: [String: Health]()) { $0[$1.0] = $1.1 }
        }
        return candidates.compactMap { server in
            switch health[server.address] {
            case .good: (server, true)
            case .turnedAway: (server, false)
            default: nil
            }
        }
    }

    /// Servers for SideStore, best first. It keeps one client info for every server, so
    /// the two that are always a Mac come before lillq's pool, which can switch.
    nonisolated private static let forSideStore = [
        "https://mac-ani.jkcoxson.com", "https://new.ani.sidestore.io", "https://anisette.lillq.me",
    ]

    /// The server SideStore should use. AltLoad's own sign-in doesn't use this.
    nonisolated static func serverForSideStore() async -> String {
        for address in forSideStore where await check(address) == .good { return address }
        return forSideStore[0]
    }

    /// Whether one server answers in a way Apple accepts.
    nonisolated static func works(_ address: String) async -> Bool {
        await check(address) == .good
    }

    private enum Health {
        case good
        /// Answers, but describes itself in a way Apple refuses with HTTP 503.
        case turnedAway
        case dead
    }

    /// Quick check that a v3 server answers, and with what client info.
    nonisolated private static func check(_ address: String) async -> Health {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces) + "/v3/client_info") else { return .dead }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = json["client_info"] as? String else { return .dead }
        return info.contains("<macOS;") ? .turnedAway : .good
    }

    /// Removes the anisette identities AltLoad provisioned, so the next sign-in
    /// starts clean. Useful after Apple rejects one.
    nonisolated static func resetProvisioning() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/anisette", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }
}
