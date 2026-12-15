import Foundation

/// Several source apps installed one after another. The Apple ID is asked once, for
/// the first app, and kept in memory until the queue ends. The next apps download
/// while the one before them installs, so their download time is mostly hidden.
@MainActor
final class InstallQueue: ObservableObject {
    static let shared = InstallQueue()

    /// Apps still to come, in order. The one being installed isn't in it.
    @Published private(set) var waiting: [SourceApp] = []
    /// The app being installed now.
    @Published private(set) var current: SourceApp?
    /// How many apps the queue started with, or 0 when no queue runs.
    @Published private(set) var total = 0
    /// Apps left out because their download didn't work, with the reason.
    @Published private(set) var skipped: [(name: String, reason: String)] = []

    private var credentials: AppleIDCredentials?
    private var downloaded: [String: URL] = [:]
    private var failed: [String: String] = [:]
    private var prefetch: Task<Void, Never>?
    private var advance: Task<Void, Never>?
    /// True while the queue itself closes one flow and opens the next, so that
    /// closing doesn't count as the user stopping the queue.
    private var switching = false

    var isActive: Bool { total > 0 }
    /// 1 for the first app.
    var position: Int { total - waiting.count }
    var hasNext: Bool { isActive && !waiting.isEmpty }

    private init() {}

    func start(_ apps: [SourceApp]) {
        guard !isActive, !InstallController.shared.isBusy else { return }
        let apps = apps.filter { $0.latest != nil }
        guard !apps.isEmpty else { return }
        AppLog.shared.info(.install, "Queue: \(apps.count) apps (\(apps.map(\.name).joined(separator: ", ")))")
        waiting = apps
        total = apps.count
        skipped = []
        credentials = nil
        downloaded = [:]
        failed = [:]
        prefetch = Task { await downloadAll(apps) }
        Task { await next() }
    }

    /// The sign-in the user gave for the first app, used for the rest.
    func remember(_ credentials: AppleIDCredentials) {
        guard isActive else { return }
        self.credentials = credentials
    }

    /// Called when an app installed. The next one starts after a short look at the result.
    func didInstall() {
        guard isActive, advance == nil else { return }
        guard hasNext else {
            AppLog.shared.info(.install, "Queue: done")
            end(keepSkipped: true)
            return
        }
        advance = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            advance = nil
            await next()
        }
    }

    /// Starts the next app at once: after an install, or instead of one that failed.
    func skipToNext() {
        advance?.cancel()
        advance = nil
        Task { await next() }
    }

    /// The user closed the flow: what's left of the queue is dropped.
    func flowClosed() {
        guard !switching else { return }
        guard isActive else {
            // The last queue's list of left-out apps was shown with its last install.
            skipped = []
            return
        }
        AppLog.shared.info(.install, "Queue: stopped with \(waiting.count) left")
        end(keepSkipped: false)
    }

    private func end(keepSkipped: Bool) {
        advance?.cancel()
        advance = nil
        prefetch?.cancel()
        prefetch = nil
        waiting = []
        current = nil
        total = 0
        credentials = nil
        if !keepSkipped { skipped = [] }
        // Downloads that never got installed are left in the cache like any other;
        // the next download of the same app replaces them.
        downloaded = [:]
        failed = [:]
    }

    private func next() async {
        guard isActive else { return }
        guard !waiting.isEmpty else {
            end(keepSkipped: true)
            return
        }
        let app = waiting.removeFirst()
        current = app
        let ipa: URL
        do {
            ipa = try await file(for: app)
        } catch {
            AppLog.shared.error(.install, "Queue: couldn't download \(app.name): \(error.localizedDescription)")
            skipped.append((app.name, error.localizedDescription))
            await next()
            return
        }
        guard isActive else { return }
        let controller = InstallController.shared
        switching = true
        if controller.flow != nil {
            controller.finish()
            // The full-screen flow closes and opens again for the next app.
            try? await Task.sleep(for: .milliseconds(700))
        }
        switching = false
        guard isActive else { return }
        guard !controller.isBusy else {
            AppLog.shared.error(.install, "Queue: stopped, another install is running")
            end(keepSkipped: false)
            return
        }
        controller.begin(.ipa(ipa))
        if let credentials { controller.installQueued(with: credentials) }
    }

    /// The app's IPA, once the download in the background has it.
    private func file(for app: SourceApp) async throws -> URL {
        while isActive {
            if let url = downloaded[app.id] { return url }
            if let reason = failed[app.id] { throw QueueError.download(reason) }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw CancellationError()
    }

    /// One at a time, in queue order, so the next app is ready first.
    private func downloadAll(_ apps: [SourceApp]) async {
        for app in apps {
            guard !Task.isCancelled, let version = app.latest else { continue }
            // A download the user started from a pill finishes first.
            while AppSources.shared.download != nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
            }
            do {
                downloaded[app.id] = try await AppSources.shared.downloadIPA(app, version)
            } catch {
                failed[app.id] = error.localizedDescription
            }
        }
    }

    enum QueueError: LocalizedError {
        case download(String)
        var errorDescription: String? {
            switch self { case .download(let reason): reason }
        }
    }
}
