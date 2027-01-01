import Foundation
@preconcurrency import UserNotifications

/// Newer versions of the apps AltLoad signed: Update All, and a notification from the
/// background, once per version.
@MainActor
enum AppUpdates {
    static let enabledKey = "appUpdates.notify"
    private static let toldKey = "appUpdates.told"

    static var isOn: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// Updates from sources, one per app. What Update All installs.
    static var fromSources: [SourceApp] {
        let controller = InstallController.shared, sources = AppSources.shared
        return controller.apps.compactMap { app in
            guard app.store == nil, app.signingCertID == nil, !controller.isDeactivated(app),
                  let source = sources.sourceApp(for: app), sources.hasUpdate(source) else { return nil }
            return source
        }
    }

    /// Looks for updates while AltLoad is in the background. In front, the list shows them.
    static func checkInBackground() async {
        guard isOn, !Task.isCancelled else { return }
        let controller = InstallController.shared
        if !AppSources.shared.urls.isEmpty { await AppSources.shared.refresh() }
        await controller.loadCatalogs()
        guard !Task.isCancelled else { return }

        let quiet = AppSources.shared.quietSources
        var found = fromSources.filter { !quiet.contains($0.sourceURL.absoluteString) }.compactMap { app in app.latest.map { (name: app.name, key: "\(app.bundleIdentifier)@\($0.version)") } }
        // AltLoad announces its own updates.
        for app in controller.apps where !controller.isDeactivated(app) {
            guard let store = app.store, store != .altload, controller.updateAvailable(store), let release = controller.releases[store] else { continue }
            found.append((app.name, "\(app.bundleID)@\(release.version)"))
        }
        let told = Set(UserDefaults.standard.stringArray(forKey: toldKey) ?? [])
        // Only what's still an update is kept, so the list doesn't grow.
        UserDefaults.standard.set(found.map(\.key), forKey: toldKey)
        let new = found.filter { !told.contains($0.key) }
        guard !new.isEmpty else { return }
        AppLog.shared.info(.install, "Updates found: \(new.map(\.key).joined(separator: ", "))")

        let content = UNMutableNotificationContent()
        content.title = String(localized: "App updates available")
        content.body = new.map(\.name).formatted(.list(type: .and))
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "altload.appupdates", content: content, trigger: nil))
    }
}
