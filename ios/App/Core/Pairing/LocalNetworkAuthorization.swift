import Foundation
import Network
import UIKit

@MainActor
final class LocalNetworkAuthorization {
    private var browser: NWBrowser?
    private var listener: NWListener?
    private var continuation: CheckedContinuation<Bool, Never>?

    /// kDNSServiceErr_PolicyDenied
    nonisolated private static let policyDenied: Int32 = -65570

    private let probeType = "_altloadprobe._tcp"

    /// Without Wi-Fi nothing can answer the probe, so it only gives the permission
    /// prompt a moment to show, and pairing goes ahead over this iPhone itself.
    func request() async -> Bool {
        guard NetworkStatus.hasLocalNetwork else {
            _ = await probe(timeout: 4)
            return true
        }
        return await probe(timeout: 60)
    }

    private func probe(timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            self.continuation = cont

            let params = NWParameters.tcp
            params.includePeerToPeer = true

            let listener = try? NWListener(using: params)
            listener?.service = NWListener.Service(name: "AltLoadProbe", type: probeType)
            listener?.newConnectionHandler = { $0.cancel() }
            listener?.stateUpdateHandler = { [weak self] state in
                if case .failed = state {
                    MainActor.assumeIsolated { self?.finish(false) }
                }
                // A refused permission shows up as waiting, not failing.
                if case .waiting(.dns(let code)) = state, code == Self.policyDenied {
                    MainActor.assumeIsolated { self?.checkDenied() }
                }
            }
            self.listener = listener

            let browser = NWBrowser(for: .bonjour(type: probeType, domain: nil), using: params)
            browser.stateUpdateHandler = { [weak self] state in
                if case .failed = state {
                    MainActor.assumeIsolated { self?.finish(false) }
                }
                // A refused permission shows up as waiting, not failing.
                if case .waiting(.dns(let code)) = state, code == Self.policyDenied {
                    MainActor.assumeIsolated { self?.checkDenied() }
                }
            }
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                if !results.isEmpty {
                    MainActor.assumeIsolated { self?.finish(true) }
                }
            }
            self.browser = browser

            listener?.start(queue: .main)
            browser.start(queue: .main)

            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                MainActor.assumeIsolated { self?.finish(false) }
            }
        }
    }

    /// iOS refuses while its question is still on screen, when AltLoad isn't active, so
    /// only a refusal that lasts with AltLoad in front counts.
    private func checkDenied() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            while continuation != nil {
                if UIApplication.shared.applicationState == .active,
                   case .waiting(.dns(let code))? = browser?.state, code == Self.policyDenied {
                    finish(false)
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func finish(_ authorized: Bool) {
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(returning: authorized)
        browser?.cancel(); browser = nil
        listener?.cancel(); listener = nil
    }
}
