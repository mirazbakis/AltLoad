import AltLoadFFI
import Foundation
import Network

/// Where remotepairingd listens on this iPhone. iOS gives it a free port when the
/// service starts, usually 49152 but not always (after a restart it can move), and
/// advertises it over Bonjour as `_remotepairing._tcp`. AltLoad reaches it through
/// the loopback VPN, so the host stays the VPN target and only the port is looked up.
enum RemotePairingPort {
    /// Tried after the Bonjour results. If none of them is the pairing service, the
    /// core knocks on the iPhone's other ports to find it.
    static let usualPorts = [49152]
    private static let lastKey = "vpn.remotePairingPort"
    /// The ports in the last log line, so repeats aren't logged.
    @MainActor private static var lastLoggedPorts: String?

    /// The last port Bonjour reported, tried first when Bonjour finds nothing.
    static var lastKnown: Int? {
        get { (UserDefaults.standard.object(forKey: lastKey) as? Int).flatMap { $0 > 0 ? $0 : nil } }
        set { UserDefaults.standard.set(newValue, forKey: lastKey) }
    }

    /// Where other devices on this network listen, for installing on someone else's
    /// iPhone. The core skips the ones that don't match its pairing file.
    @MainActor
    static func nearby() async -> [SelfEndpoint] {
        await RemotePairingBrowser().run(timeout: 5).flatMap { service in
            service.hosts.map { SelfEndpoint(host: $0, port: service.port, identifier: service.identifier, authTag: service.authTag) }
        }
    }

    /// Endpoints for the core, best first. The core tries each in turn and skips
    /// advertisements whose auth tag doesn't match the pairing file.
    @MainActor
    static func endpoints(host: String = LoopbackVPN.targetIP) async -> [SelfEndpoint] {
        // Other iPhones on the network advertise it too; only this one's is of use here.
        let mine = NetworkStatus.ownAddresses
        var found = await RemotePairingBrowser().run(timeout: 2.5, settle: 0.4).filter { !mine.isDisjoint(with: $0.hosts) }
        // Nothing advertised yet, and the ports AltLoad knows refuse: the iPhone gets more
        // time to say which port it uses before anything gives up.
        if found.isEmpty, LoopbackVPN.isActive, await allRefused([lastKnown].compactMap { $0 } + usualPorts, host: host) {
            AppLog.shared.info(.vpn, "The known pairing ports refuse, asking for the advertised one again")
            found = await RemotePairingBrowser().run(timeout: 6, settle: 0.6).filter { !mine.isDisjoint(with: $0.hosts) }
        }
        var result: [SelfEndpoint] = []
        var seen = Set<Int>()
        func add(_ port: Int, identifier: String? = nil, authTag: String? = nil) {
            guard port > 0, port != Int(AltServerHost.wiredPort), port != AltServerHost.wifiPort.map(Int.init),
                  seen.insert(port).inserted else { return }
            result.append(SelfEndpoint(host: host, port: port, identifier: identifier, authTag: authTag))
        }
        for service in found {
            add(service.port, identifier: service.identifier, authTag: service.authTag)
        }
        if let first = found.first { lastKnown = first.port }
        if let lastKnown { add(lastKnown) }
        usualPorts.forEach { add($0) }

        // Looked up before every device call, so only a change is worth a log line.
        let ports = found.map { String($0.port) }.joined(separator: ", ")
        if ports != lastLoggedPorts {
            lastLoggedPorts = ports
            AppLog.shared.info(.vpn, found.isEmpty
                ? "Bonjour found no remote pairing service; trying the usual ports"
                : "Remote pairing advertised on port \(ports)")
        }
        return result
    }
}

extension RemotePairingPort {
    private static func allRefused(_ ports: [Int], host: String) async -> Bool {
        // AltLoad's own AltServer answers there, which says nothing about remotepairingd.
        for port in ports where port != AltServerHost.wifiPort.map(Int.init) {
            if await !refuses(port, host: host) { return false }
        }
        return true
    }

    /// Whether a port turns a connection away at once. Slow or unreachable isn't refused.
    private static func refuses(_ port: Int, host: String) async -> Bool {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let answer = RefusalAnswer()
        return await withCheckedContinuation { continuation in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    answer.give(false, to: continuation)
                case .waiting(let error), .failed(let error):
                    if case .posix(let code) = error { answer.give(code == .ECONNREFUSED, to: continuation) }
                    else { answer.give(false, to: continuation) }
                default:
                    break
                }
            }
            let queue = DispatchQueue(label: "altload.port-check")
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 2) {
                answer.give(false, to: continuation)
                connection.cancel()
            }
        }
    }

    /// Answers once; only used on the connection's queue.
    private final class RefusalAnswer: @unchecked Sendable {
        private var given = false
        func give(_ value: Bool, to continuation: CheckedContinuation<Bool, Never>) {
            guard !given else { return }
            given = true
            continuation.resume(returning: value)
        }
    }
}

/// One `_remotepairing._tcp` advertisement.
struct RemotePairingService: Sendable {
    let port: Int
    let identifier: String?
    let authTag: String?
    var hosts: [String] = []
}

/// Browses for `_remotepairing._tcp` and resolves each result's port and TXT record.
/// The iPhone sees its own advertisement, and any other devices' on the same Wi-Fi.
@MainActor
private final class RemotePairingBrowser: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var pending: [NetService] = []
    private var found: [RemotePairingService] = []
    private var continuation: CheckedContinuation<[RemotePairingService], Never>?

    private var settle: TimeInterval?

    /// With `settle`, ends that long after this iPhone's own answer instead of at the timeout.
    func run(timeout: TimeInterval, settle: TimeInterval? = nil) async -> [RemotePairingService] {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            self.settle = settle
            browser.delegate = self
            browser.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish()
            }
        }
    }

    private func finish() {
        guard let continuation else { return }
        self.continuation = nil
        browser.stop()
        pending.forEach { $0.stop() }
        pending.removeAll()
        continuation.resume(returning: found)
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        MainActor.assumeIsolated {
            pending.append(service)
            service.delegate = self
            service.resolve(withTimeout: 2)
        }
    }

    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        MainActor.assumeIsolated { finish() }
    }

    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            let hosts = Self.ipv4(sender)
            guard sender.port > 0, !found.contains(where: { $0.port == sender.port && $0.hosts == hosts }) else { return }
            var identifier: String?
            var authTag: String?
            if let data = sender.txtRecordData() {
                let txt = NetService.dictionary(fromTXTRecord: data)
                identifier = txt["identifier"].flatMap { String(data: $0, encoding: .utf8) }
                authTag = txt["authTag"].flatMap { String(data: $0, encoding: .utf8) }
            }
            found.append(RemotePairingService(port: sender.port, identifier: identifier, authTag: authTag, hosts: hosts))
            if let settle, !NetworkStatus.ownAddresses.isDisjoint(with: hosts) {
                DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak self] in self?.finish() }
            }
        }
    }

    private static func ipv4(_ service: NetService) -> [String] {
        (service.addresses ?? []).compactMap { data in
            data.withUnsafeBytes { raw -> String? in
                guard let addr = raw.bindMemory(to: sockaddr.self).baseAddress,
                      addr.pointee.sa_family == sa_family_t(AF_INET) else { return nil }
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getnameinfo(addr, socklen_t(data.count), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
                return String(cString: host)
            }
        }
    }
}

extension Array where Element == SelfEndpoint {
    /// The endpoints as a C array for the core. `c` copies a string and keeps it
    /// alive until the caller frees it; free the returned buffer with `deallocate()`.
    func cArray(_ c: (String) -> UnsafePointer<CChar>?) -> UnsafeMutablePointer<AltLoadEndpoint> {
        let buffer = UnsafeMutablePointer<AltLoadEndpoint>.allocate(capacity: Swift.max(count, 1))
        for (i, e) in enumerated() {
            buffer[i] = AltLoadEndpoint(
                host: c(e.host),
                port: UInt16(clamping: e.port),
                identifier: e.identifier.flatMap { c($0) },
                auth_tag: e.authTag.flatMap { c($0) })
        }
        return buffer
    }
}
