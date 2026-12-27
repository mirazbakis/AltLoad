import ActivityKit
import Foundation

/// Shows an install in the Dynamic Island and on the Lock Screen, and keeps AltLoad running
/// when the user leaves it meanwhile.
@MainActor
final class InstallActivity {
    static let shared = InstallActivity()

    private typealias State = InstallActivityAttributes.ContentState
    private var activity: Activity<InstallActivityAttributes>?
    private var shown: State?
    private let keepAlive = KeepAlive()
    private var isAwake = false

    private init() {
        // Left over from a launch that ended in the middle.
        for old in Activity<InstallActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func follow(_ install: InstallController) {
        guard let title = install.activityTitle else { return }
        switch install.phase {
        case .idle:
            finish(nil)
        case .success:
            finish(State(status: .done, text: String(localized: "Installed"), progress: 1))
        case .failed:
            finish(State(status: .failed, text: String(localized: "Open AltLoad to see what went wrong."), progress: install.overallProgress))
        case .needsVPN, .switchVPN:
            show(State(status: .needsYou, text: String(localized: "Turn on the VPN"), progress: install.overallProgress), title)
        case .checking, .downloading, .working:
            stayAwake(true)
            if install.twoFactor != nil {
                show(State(status: .needsYou, text: String(localized: "Enter the code from Apple"), progress: install.overallProgress), title)
            } else if install.revoke != nil {
                show(State(status: .needsYou, text: String(localized: "Choose a certificate"), progress: install.overallProgress), title)
            } else {
                show(State(status: .working, text: install.activityStep, progress: install.overallProgress), title)
            }
        }
    }

    private func show(_ state: State, _ title: String) {
        guard let activity else {
            // iOS only lets one start while AltLoad is in front, which it is when an install begins.
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            self.activity = try? Activity.request(attributes: InstallActivityAttributes(appName: title),
                                                  content: ActivityContent(state: state, staleDate: nil, relevanceScore: 90))
            shown = state
            return
        }
        // Not for every percent: iOS slows down activities that change all the time.
        if let shown, shown.status == state.status, shown.text == state.text, abs(shown.progress - state.progress) < 0.03 { return }
        if state.status == .needsYou, shown?.status != .needsYou { Sounds.attention.play() }
        shown = state
        Task { await activity.update(ActivityContent(state: state, staleDate: nil, relevanceScore: state.status == .needsYou ? 100 : 90)) }
    }

    private func finish(_ state: State?) {
        // Only for the end of something that was going on.
        if isAwake || shown != nil, let state { (state.status == .done ? Sounds.done : .failed).play() }
        stayAwake(false)
        shown = nil
        guard let activity else { return }
        self.activity = nil
        Task {
            await activity.end(state.map { ActivityContent(state: $0, staleDate: nil) },
                               dismissalPolicy: state == nil ? .immediate : .after(.now + (state?.status == .done ? 6 : 60)))
        }
    }

    private func stayAwake(_ on: Bool) {
        guard on != isAwake else { return }
        isAwake = on
        if on { keepAlive.startAudio() } else { keepAlive.stopAudio() }
    }
}
