import UIKit

/// Brings an installed app to the front.
@MainActor
enum AppOpener {
    static let afterInstallKey = "install.openAfter"
    static var opensAfterInstall: Bool { UserDefaults.standard.bool(forKey: afterInstallKey) }

    /// The stores have a link of their own. Any other app is launched over the tunnel, which
    /// needs the Developer Disk Image.
    static func open(_ app: InstalledApp) async throws {
        if let store = app.store, let link = URL(string: "\(store.queryScheme)://"), UIApplication.shared.canOpenURL(link),
           await UIApplication.shared.open(link) { return }
        let ddi = try await DeveloperDiskImage.ensureDownloaded()
        try await DeviceOps.run(["op": "launch_app", "bundleId": app.bundleID, "ddiDir": ddi.path])
    }
}
