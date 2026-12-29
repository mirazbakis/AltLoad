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

    /// The check stops once this many are certain to answer. The rest follow unchecked.
    nonisolated private static let enough = 3

    /// Run Apple's Android library. Apple takes the password and the code through these and
    /// then refuses to finish (-80046), so Automatic leaves them out.
    nonisolated private static let android: Set<String> = [
        "https://ani.sidestore.io", "https://ani.sidestore.app", "https://ani.sidestore.zip",
        "https://ani.846969.xyz", "https://ani.npeg.us",
    ]

    /// In the order Automatic tries them, whichever answer. On 26 December 2026 all of them
    /// gave Apple sign-in data but Lill q (offline) and win.ani.sidestore.io (502).
    /// Servers of different people come first, so one outage doesn't take out all three.
    /// iloader's often fails at sign-in though it answers the check, so it's last.
    static let builtIn: [AnisetteServer] = [
        AnisetteServer(name: "SideStore (New)", address: "https://new.ani.sidestore.io"),
        AnisetteServer(name: "Lill q", address: "https://anisette.lillq.me"),
        AnisetteServer(name: "StikStore", address: "https://ani3.stikstore.app"),
        AnisetteServer(name: "jkcoxson (Mac ADI)", address: "https://mac-ani.jkcoxson.com"),
        AnisetteServer(name: "jkcoxson (Windows ADI)", address: "https://ani.jkcoxson.com"),
        AnisetteServer(name: "StikStore 2", address: "https://ani2.stikstore.app"),
        AnisetteServer(name: "SideStore", address: "https://ani.sidestore.io"),
        AnisetteServer(name: "SideStore (.app)", address: "https://ani.sidestore.app"),
        AnisetteServer(name: "SideStore (.zip)", address: "https://ani.sidestore.zip"),
        AnisetteServer(name: "SideStore (.xyz)", address: "https://ani.846969.xyz"),
        AnisetteServer(name: "nythepegasus", address: "https://ani.npeg.us"),
        AnisetteServer(name: "SideStore (Windows ADI)", address: "https://win.ani.sidestore.io"),
        AnisetteServer(name: "iloader", address: "https://ani.iloader.app")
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
    /// A server the user picked is the only one, unless `withOthers` puts the rest after it.
    /// Servers that don't answer are dropped.
    func signInList(preferred: String, withOthers: Bool = false) async -> String {
        let pinned = preferred != Self.automatic && !preferred.isEmpty
        if pinned, !withOthers {
            AppLog.shared.info(.account, "Anisette server (picked in Settings): \(URL(string: preferred)?.host() ?? preferred)")
            return preferred
        }
        // Only the built-in ones: many on the live list run Apple's Android library, which
        // Apple turns down after the password. They can still be picked in Settings.
        var order = Self.builtIn.map(\.address).filter { !Self.android.contains($0) }
        if pinned {
            order.removeAll { $0 == preferred }
            order.insert(preferred, at: 0)
        }
        let candidates = order
        let health = await withTaskGroup(of: (String, Health).self) { group in
            for address in candidates {
                group.addTask { (address, await Self.check(address)) }
            }
            var results: [String: Health] = [:]
            // Done once the first three that work are certain, without waiting for the rest.
            for await (address, found) in group {
                results[address] = found
                let answered = candidates.prefix { results[$0] != nil }
                if answered.filter({ results[$0] != .dead }).count >= Self.enough { break }
            }
            group.cancelAll()
            return results
        }
        // The core corrects servers that describe themselves in a way Apple refuses.
        var picked = candidates.filter { health[$0] == .good || health[$0] == .turnedAway }
        picked += candidates.filter { health[$0] == nil }
        // A server the user chose is always tried, even if the check missed it.
        if pinned {
            picked.removeAll { $0 == preferred }
            picked.insert(preferred, at: 0)
        }
        if picked.isEmpty { picked = candidates.filter { $0 != "https://anisette.lillq.me" } }
        // Problem reports need this to tell Apple's answer from the server's.
        let hosts = { (list: [String]) in list.map { URL(string: $0)?.host() ?? $0 }.joined(separator: ", ") }
        AppLog.shared.info(.account, "Anisette servers\(pinned ? " (picked in Settings)" : ""): \(hosts(picked))")
        let dead = candidates.filter { health[$0] == .dead }
        if !dead.isEmpty { AppLog.shared.info(.account, "Anisette servers not answering: \(hosts(dead))") }
        return picked.joined(separator: "\n")
    }

    /// The servers that answer, and whether Apple accepts what they say they are.
    func report() async -> [(server: AnisetteServer, accepted: Bool)] {
        let candidates = Array(servers.prefix(Self.builtIn.count))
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

    /// How long each server on the list takes to answer, nil when it doesn't. Fastest first.
    func measure(_ found: @escaping @MainActor (AnisetteServer, Duration?) -> Void) async {
        await withTaskGroup(of: (AnisetteServer, Duration?).self) { group in
            for server in servers {
                group.addTask {
                    let clock = ContinuousClock()
                    let start = clock.now
                    return (server, await Self.check(server.address) == .dead ? nil : clock.now - start)
                }
            }
            for await (server, time) in group { found(server, time) }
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

    /// The core starts with the server that worked last. Picking one in Settings undoes that.
    nonisolated static func forgetLastWorking() {
        let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/anisette/worked")
        try? FileManager.default.removeItem(at: file)
    }

    /// Removes the anisette identities AltLoad provisioned, so the next sign-in
    /// starts clean. Useful after Apple rejects one. The saved sessions belong to them, so
    /// those go too.
    nonisolated static func resetProvisioning() {
        AppleIDStore.forgetAllSessions()
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/anisette", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }
}
