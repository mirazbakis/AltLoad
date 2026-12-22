import AltLoadFFI
import Foundation
import Network
import UIKit

/// The tunnel to this iPhone on mobile data. Without Wi-Fi, iOS refuses new tunnels
/// while mobile data is on, but takes them in Airplane Mode, and one opened then goes
/// on working once mobile data is back. So the user is walked through Airplane Mode
/// once, and the tunnel opened there is kept for everything after.
@MainActor
final class MobileDataLink: ObservableObject {
    static let shared = MobileDataLink()

    /// How mobile data gets out of the way. Airplane Mode by hand is the default.
    enum Method: String { case airplane, shortcuts }
    static let methodKey = "mobileData.method"
    static let offShortcut = "AltLoad Data Off"
    static let onShortcut = "AltLoad Data On"
    static var method: Method { UserDefaults.standard.string(forKey: methodKey).flatMap(Method.init) ?? .airplane }

    /// Runs one of the two shortcuts, which comes back to AltLoad when it's done.
    static func runShortcut(on: Bool) {
        var link = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        link.queryItems = [
            URLQueryItem(name: "name", value: on ? onShortcut : offShortcut),
            URLQueryItem(name: "x-success", value: "altload://mobile-data"),
            URLQueryItem(name: "x-cancel", value: "altload://mobile-data"),
            URLQueryItem(name: "x-error", value: "altload://mobile-data"),
        ]
        guard let url = link.url else { return }
        AppLog.shared.info(.vpn, "Running the shortcut that turns mobile data \(on ? "on" : "off")")
        UIApplication.shared.open(url)
    }

    enum Step: Equatable {
        case turnOn
        case connecting
        case turnOff
    }

    /// The step on screen, or nil.
    @Published private(set) var step: Step?
    @Published private(set) var vpnOff = false

    private let monitor = NWPathMonitor()
    private let cellular = NWPathMonitor(requiredInterfaceType: .cellular)
    private let wifi = NWPathMonitor(requiredInterfaceType: .wifi)
    private let wired = NWPathMonitor(requiredInterfaceType: .wiredEthernet)
    private var path: NWPath?
    private var cellularPath: NWPath?
    private var skipWait = false
    private var cancelled = false

    private init() {
        monitor.pathUpdateHandler = { path in Task { @MainActor in self.update(path) } }
        cellular.pathUpdateHandler = { path in Task { @MainActor in self.cellularPath = path } }
        wifi.pathUpdateHandler = { path in
            Task { @MainActor in
                // Joining Wi-Fi settles the question for this network.
                if path.status == .satisfied { self.doubtsLocalNetwork = false }
            }
        }
        monitor.start(queue: .main)
        cellular.start(queue: .main)
        wifi.start(queue: .main)
        wired.start(queue: .main)
    }

    private func update(_ path: NWPath) {
        self.path = path
        // Wi-Fi opens new tunnels, so the kept one isn't needed any more.
        if hasLocalNetwork, kept {
            kept = false
            DispatchQueue.global().async { altload_drop_tunnel() }
        }
    }

    private var kept = false

    private var cellularOn: Bool { (cellularPath ?? cellular.currentPath).status == .satisfied }
    private var online: Bool { (path ?? monitor.currentPath).status == .satisfied }

    /// Set when a local network that isn't Wi-Fi (this iPhone's own Personal Hotspot,
    /// say) was taken for one, and iOS still refused the tunnel. Joining Wi-Fi clears it.
    private var doubtsLocalNetwork = false

    private var wifiJoined: Bool { wifi.currentPath.status == .satisfied || wired.currentPath.status == .satisfied }

    /// A network to open tunnels on, as far as AltLoad can tell.
    private var hasLocalNetwork: Bool { NetworkStatus.hasLocalNetwork && !doubtsLocalNetwork }

    /// Mobile data without Wi-Fi: new tunnels are refused.
    var isNeeded: Bool { !hasLocalNetwork && cellularOn }

    /// After iOS refused the tunnel: whether that may be because what looked like Wi-Fi
    /// isn't, so the Airplane Mode steps are worth a try. True at most once per network.
    func shouldDoubtLocalNetwork(after message: String) -> Bool {
        guard cellularOn, hasLocalNetwork, !wifiJoined,
              message.contains("Connection refused") || message.contains("nothing answered") else { return false }
        doubtsLocalNetwork = true
        AppLog.shared.info(.vpn, "The tunnel was refused on a network that isn't Wi-Fi; trying the mobile data steps")
        return true
    }

    /// For the log: iOS refuses tunnels on mobile data, so a failed one needs this.
    var summary: String {
        let network = wifiJoined ? "Wi-Fi" : NetworkStatus.hasLocalNetwork ? "a local network that isn't Wi-Fi" : "no Wi-Fi"
        return "\(network)\(doubtsLocalNetwork ? " (treated as none)" : ""), mobile data \(cellularOn ? "on" : "off")"
    }

    enum LinkError: LocalizedError {
        case cancelled
        case notInteractive
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .cancelled: String(localized: "Cancelled.")
            case .notInteractive: String(localized: "On mobile data, AltLoad can only connect while you're using it. Join Wi-Fi, or start this in AltLoad.")
            case .failed(let message): message
            }
        }
    }

    /// Makes sure a tunnel can be used: does nothing on Wi-Fi or when the kept one still
    /// answers, and otherwise walks through Airplane Mode. `interactive` is false for
    /// what nobody is there to answer.
    func ensure(pairingPath: String, interactive: Bool) async throws {
        guard isNeeded else { return }
        if kept {
            let alive = await Self.onQueue { pairingPath.withCString { altload_tunnel_is_kept($0) } }
            if alive { return }
            kept = false
        }
        guard interactive, step == nil else { throw LinkError.notInteractive }

        AppLog.shared.info(.vpn, "Mobile data: asking for Airplane Mode")
        cancelled = false
        skipWait = false
        defer { step = nil }

        let usesShortcuts = Self.method == .shortcuts
        // Whatever happens next, mobile data doesn't stay off.
        var turnedOff = false
        defer { if turnedOff { Self.runShortcut(on: true) } }

        step = .turnOn
        if usesShortcuts {
            turnedOff = true
            Self.runShortcut(on: false)
        }
        try await wait {
            self.vpnOff = !LoopbackVPN.isActive
            return (!self.cellularOn || self.hasLocalNetwork) && LoopbackVPN.isActive
        }
        guard !hasLocalNetwork else { return }

        step = .connecting
        // The listener takes a moment to open.
        try await Task.sleep(for: .seconds(1.5))
        var failure: String?
        for attempt in 1...3 {
            failure = await open(pairingPath: pairingPath)
            if failure == nil || cancelled { break }
            AppLog.shared.error(.vpn, "Mobile data: try \(attempt) failed: \(failure ?? "")")
            try await Task.sleep(for: .seconds(2))
        }
        if cancelled { throw LinkError.cancelled }
        if let failure {
            AppLog.shared.error(.vpn, "Mobile data: couldn't open the tunnel")
            throw LinkError.failed(failure)
        }
        kept = true
        AppLog.shared.info(.vpn, "Mobile data: tunnel open, asking for mobile data again")

        skipWait = false
        step = .turnOff
        if turnedOff {
            turnedOff = false
            Self.runShortcut(on: true)
        }
        try await wait { self.online }
        AppLog.shared.info(.vpn, "Mobile data: back online")
    }

    /// For when iOS doesn't report the change.
    func goOn() { skipWait = true }

    func cancel() {
        cancelled = true
        skipWait = true
    }

    private func wait(until done: @escaping () -> Bool) async throws {
        while !done() {
            if cancelled { throw LinkError.cancelled }
            if skipWait { skipWait = false; return }
            try await Task.sleep(for: .milliseconds(400))
        }
        if cancelled { throw LinkError.cancelled }
    }

    /// Nil once the tunnel is open, else why not.
    private func open(pairingPath: String) async -> String? {
        let endpoints = await RemotePairingPort.endpoints()
        return await Self.onQueue {
            var owned: [UnsafeMutablePointer<CChar>] = []
            defer { owned.forEach { free($0) } }
            func c(_ s: String) -> UnsafePointer<CChar>? {
                guard let p = strdup(s) else { return nil }
                owned.append(p)
                return UnsafePointer(p)
            }
            let buffer = endpoints.cArray(c)
            defer { buffer.deallocate() }
            var config = AltLoadInstallConfig(
                apple_id: nil, password: nil, anisette_url: nil,
                pairing_file_path: c(pairingPath),
                host_name: c("AltLoad"),
                endpoints: UnsafePointer(buffer),
                endpoint_count: endpoints.count,
                ipa_path: nil, device_name: nil, machine_name: nil, server_id: nil,
                capabilities: nil, extensions_mode: 0)
            var error: UnsafeMutablePointer<CChar>?
            let code = altload_keep_tunnel(&config, &error)
            let text = error.map { String(cString: $0) } ?? ""
            if let error { altload_string_free(error) }
            return code == 0 ? nil : (text.isEmpty ? String(localized: "Couldn't open the tunnel (code \(code)).") : text)
        }
    }

    private static func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }
}
