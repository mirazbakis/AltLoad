import Foundation
@preconcurrency import UserNotifications

/// How a refresh nobody watches went, in one line.
struct RefreshReport {
    let worked: Bool
    let text: String
}

extension InstallController {
    /// Apps that can be refreshed without asking anything: signed with an Apple ID, still
    /// on the iPhone, and with an IPA to go back to.
    var refreshable: [InstalledApp] {
        apps.filter { $0.refreshTarget != nil && $0.signingCertID == nil && !isDeactivated($0) }
    }

    /// The same, in the order to refresh them: what stops opening first goes first, and
    /// AltLoad itself goes last.
    var refreshOrder: [InstalledApp] {
        refreshable.sorted {
            let mine = (SelfApp.isSelf($0.bundleID), SelfApp.isSelf($1.bundleID))
            if mine.0 != mine.1 { return mine.1 }
            return ($0.expiration ?? .distantFuture) < ($1.expiration ?? .distantFuture)
        }
    }

    /// Waits for a refresh or install that's already running, up to a few minutes.
    func waitUntilIdle() async {
        for _ in 0..<360 where isBusy { try? await Task.sleep(for: .milliseconds(500)) }
    }

    /// A refresh that ended before it began. Those that did begin are noted by the install itself.
    private func notStarted(_ app: InstalledApp, _ text: String) -> RefreshReport {
        AppLog.shared.error(.install, "Refresh didn't start: \(text)")
        RefreshHistory.shared.add(app.name, problem: text, automatic: true)
        return .init(worked: false, text: text)
    }

    /// Refreshes one app without the install screen. For Refresh All and Shortcuts.
    func refreshAndReport(_ app: InstalledApp) async -> RefreshReport {
        let account = app.appleID ?? AppleIDStore.email
        guard !account.isEmpty, let password = AppleIDStore.password(for: account) else {
            return notStarted(app, String(localized: "\(app.name): save its Apple ID's password in AltLoad first."))
        }
        guard app.refreshTarget != nil else {
            return notStarted(app, String(localized: "\(app.name): AltLoad no longer has its IPA. Install it again."))
        }
        switch await refreshQuietly(app, credentials: AppleIDCredentials(email: account, password: password)) {
        case .success(let refreshed):
            guard let expiration = refreshed.expiration else { return .init(worked: true, text: String(localized: "\(app.name) was refreshed")) }
            return .init(worked: true, text: String(localized: "\(app.name) works until \(expiration.formatted(date: .abbreviated, time: .omitted))."))
        case .failure(.busy):
            return notStarted(app, String(localized: "\(app.name): AltLoad is busy with another install."))
        case .failure(.vpnOff):
            return notStarted(app, String(localized: "\(app.name): the VPN is off."))
        case .failure(.failed(let reason)):
            return .init(worked: false, text: "\(app.name): \(reason)")
        }
    }
}

/// The Refresh All button.
@MainActor
final class RefreshAll: ObservableObject {
    static let shared = RefreshAll()

    /// The app being refreshed, and how far through the list it is.
    @Published private(set) var current: (name: String, position: Int, total: Int)?
    /// Apps whose turn is still to come.
    @Published private(set) var waiting: Set<String> = []
    @Published var summary: String?

    private init() {}

    func start() {
        let controller = InstallController.shared
        guard current == nil, !controller.isBusy, !AutoRefresh.shared.running else { return }
        let due = controller.refreshOrder
        guard !due.isEmpty else { return }
        guard LoopbackVPN.canReachDevice else { return LoopbackVPN.turnOn() }
        AppLog.shared.info(.install, "Refresh All: \(due.count) apps")
        let keepAlive = KeepAlive()
        keepAlive.startAudio()
        Task {
            var lines: [String] = []
            waiting = Set(due.map(\.bundleID))
            for (index, app) in due.enumerated() {
                current = (app.name, index + 1, due.count)
                waiting.remove(app.bundleID)
                let report = await controller.refreshAndReport(app)
                lines.append((report.worked ? "✓ " : "✗ ") + report.text)
            }
            current = nil
            keepAlive.stopAudio()
            summary = lines.joined(separator: "\n")
        }
    }
}

/// The last refreshes and installs, and how each went.
@MainActor
final class RefreshHistory: ObservableObject {
    static let shared = RefreshHistory()

    struct Entry: Codable, Identifiable, Equatable {
        var id = UUID()
        let app: String
        let date: Date
        /// Why it didn't work, or nil when it did.
        let problem: String?
        /// Done by AltLoad itself or by a shortcut.
        let automatic: Bool
    }

    @Published private(set) var entries: [Entry]
    private static let key = "refresh.history"
    private static let limit = 60

    private init() {
        entries = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    func add(_ app: String, problem: String?, automatic: Bool) {
        entries.insert(.init(app: app, date: .now, problem: problem, automatic: automatic), at: 0)
        entries = Array(entries.prefix(Self.limit))
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}

/// The notification before an app stops opening. It doesn't depend on automatic refresh.
enum ExpiryReminder {
    static let enabledKey = "reminder.enabled"
    static let daysKey = "reminder.daysBefore"
    static let choices = 1...3

    static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var daysBefore: Int {
        let saved = UserDefaults.standard.integer(forKey: daysKey)
        return choices.contains(saved) ? saved : 1
    }

    /// When to remind about `app`, or nil when that has passed or it never expires.
    static func date(for app: InstalledApp, now: Date = .now) -> Date? {
        guard let expiration = app.expiration else { return nil }
        let day: TimeInterval = 24 * 60 * 60
        // A year-long profile gets more notice than a week-long one.
        let long = expiration.timeIntervalSince(app.signedAt ?? app.installedAt) > 60 * day
        let date = expiration.addingTimeInterval(-(long ? 7 : Double(daysBefore)) * day)
        return date > now ? date : nil
    }
}
