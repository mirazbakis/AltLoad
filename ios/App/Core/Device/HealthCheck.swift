import Foundation

/// Goes through everything an install needs, in the order it's needed, and says what to
/// do about the first thing that's wrong. Behind Settings › Fix My Connection.
@MainActor
final class HealthCheck: ObservableObject {
    static let shared = HealthCheck()

    enum Item: CaseIterable, Identifiable {
        case internet, vpn, loopback, pairing, iPhone, developerMode, appleID, anisette
        var id: Self { self }
    }

    enum State: Equatable {
        case waiting, checking, good
        /// Works, with something worth knowing.
        case note(String)
        case bad(String)
        /// Couldn't be looked at, because something before it is wrong.
        case skipped

        var isBad: Bool { if case .bad = self { true } else { false } }
    }

    /// What the button on a failed check does.
    enum Fix { case turnOnVPN, pair, showDeveloperMode, signIn, automaticAnisette }

    @Published private(set) var states: [Item: State] = [:]
    @Published private(set) var fixes: [Item: Fix] = [:]
    @Published private(set) var running = false
    @Published private(set) var lastRun: Date?

    private init() {}

    var firstProblem: Item? { Item.allCases.first { states[$0]?.isBad == true } }
    var problems: Int { states.values.filter(\.isBad).count }

    /// Puts right what AltLoad can by itself, then checks everything.
    func run() async {
        guard !running else { return }
        running = true
        states = Dictionary(uniqueKeysWithValues: Item.allCases.map { ($0, .waiting) })
        fixes = [:]
        defer {
            running = false
            lastRun = .now
            let bad = Item.allCases.filter { states[$0]?.isBad == true }
            AppLog.shared.info(.app, "Health check: \(bad.isEmpty ? "all good" : "problems with \(bad.map { "\($0)" }.joined(separator: ", "))")")
        }

        states[.internet] = .checking
        let online = await Self.reachesApple()
        if !online {
            set(.internet, .bad(String(localized: "Apple doesn't answer. Check Wi-Fi or mobile data, and turn off any other VPN.")))
        } else if MobileDataLink.shared.isNeeded {
            set(.internet, .note(String(localized: "You're on mobile data. Installs ask you to turn on Airplane Mode for a moment. Wi-Fi skips that.")))
        } else {
            set(.internet, .good)
        }

        await checkThisIPhone()
        await checkSignIn(online: online)
    }

    private func checkThisIPhone() async {
        states[.vpn] = .checking
        let paired = checkPairing()
        guard LoopbackVPN.canReachDevice else {
            set(.vpn, .bad(String(localized: "The AltLoad tunnel is off. Turn it on in WireGuard.")), fix: .turnOnVPN)
            skip(.loopback, .iPhone, .developerMode)
            return
        }
        set(.vpn, .good)

        // Connecting without the VPN has no loopback to check.
        guard LoopbackVPN.isActive else {
            skip(.loopback)
            guard paired else { return skip(.iPhone, .developerMode) }
            await checkConnection()
            return
        }
        states[.loopback] = .checking
        var loopback = await LoopbackCheck.run()
        if !loopback.isGood {
            // iOS may have taken AltLoad's end away while it was in the background.
            LoopbackVPN.restartResponder()
            loopback = await LoopbackCheck.run()
        }
        guard loopback.isGood else {
            set(.loopback, .bad(loopback.detail), fix: .turnOnVPN)
            skip(.iPhone, .developerMode)
            return
        }
        set(.loopback, .good)
        guard paired else { return skip(.iPhone, .developerMode) }
        await checkConnection()
    }

    private func checkConnection() async {
        states[.iPhone] = .checking
        states[.developerMode] = .checking
        do {
            let on = try await DeviceOps.developerMode(.status, interactive: false)
            set(.iPhone, .good)
            if on {
                set(.developerMode, .good)
            } else {
                set(.developerMode, .bad(String(localized: "Developer Mode is off. Apps you install won't open without it.")), fix: .showDeveloperMode)
            }
        } catch {
            skip(.developerMode)
            if MobileDataLink.shared.isNeeded {
                set(.iPhone, .note(String(localized: "Can't be checked on mobile data. Join Wi-Fi to check it.")))
                return
            }
            if !LoopbackVPN.isActive {
                set(.vpn, .bad(String(localized: "The AltLoad tunnel is off. Turn it on in WireGuard.")), fix: .turnOnVPN)
                return skip(.iPhone)
            }
            let message = error.localizedDescription
            if message.contains("no longer accepts the pairing file") {
                set(.iPhone, .bad(String(localized: "This iPhone doesn't know the pairing any more. Pair again.")), fix: .pair)
            } else {
                // The steps after the first line are for an error on its own; here the checks are the steps.
                set(.iPhone, .bad(String(localized: "The tunnel works, but this iPhone refuses the connection. Check that Developer Mode is on in iOS Settings › Privacy & Security. If it is, restart the iPhone.")))
                AppLog.shared.error(.vpn, "Health check: \(message.components(separatedBy: "\n").first ?? message)")
            }
        }
    }

    /// Whether there's a pairing file that can work. Needs no tunnel.
    private func checkPairing() -> Bool {
        guard let pairing = PairingStore.shared.selfPairing else {
            set(.pairing, .bad(String(localized: "This iPhone isn't paired with AltLoad yet.")), fix: .pair)
            return false
        }
        do {
            try PairingStore.checkPairingFile(at: pairing.fileURL)
            set(.pairing, .good)
            return true
        } catch {
            set(.pairing, .bad(String(localized: "The pairing file can't be used. Pair again.")), fix: .pair)
            return false
        }
    }

    private func checkSignIn(online: Bool) async {
        let email = AppleIDStore.email
        if email.isEmpty {
            set(.appleID, .note(String(localized: "Not signed in yet. AltLoad asks when you install something.")), fix: .signIn)
        } else if AppleIDStore.password(for: email) == nil {
            set(.appleID, .note(String(localized: "The password isn't saved, so apps can't refresh by themselves.")), fix: .signIn)
        } else {
            set(.appleID, .good)
        }

        guard online else { return skip(.anisette) }
        states[.anisette] = .checking
        let chosen = InstallController.shared.anisetteURL
        if chosen == AnisetteServers.automatic {
            let working = await AnisetteServers.shared.report().contains { $0.accepted }
            set(.anisette, working ? .good : .bad(String(localized: "No sign-in server answers right now. Try again in a few minutes.")))
        } else if await AnisetteServers.works(chosen) {
            set(.anisette, .good)
        } else {
            set(.anisette, .bad(String(localized: "The anisette server you picked doesn't work with Apple right now.")), fix: .automaticAnisette)
        }
    }

    private func set(_ item: Item, _ state: State, fix: Fix? = nil) {
        states[item] = state
        fixes[item] = fix
    }

    private func skip(_ items: Item...) {
        for item in items { states[item] = .skipped }
    }

    private nonisolated static func reachesApple() async -> Bool {
        let request = URLRequest(url: URL(string: "https://gsa.apple.com/")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        do {
            _ = try await URLSession.shared.data(for: request)
            return true
        } catch {
            // An answer iOS doesn't trust or can't read is still an answer.
            let code = (error as? URLError)?.code
            return code == .serverCertificateUntrusted || code == .badServerResponse || code == .cannotParseResponse
        }
    }
}
