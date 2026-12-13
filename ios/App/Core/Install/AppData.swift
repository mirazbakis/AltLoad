import Foundation

/// Data of apps taken off this iPhone to free their place, kept until they're back.
/// The core (core/src/install/appdata.rs) copies it, checks it and only then uninstalls.
enum AppData {
    enum Outcome {
        case removed
        /// Nothing was done: the app keeps data in an app group, which can't be copied.
        case hasSharedData
    }

    static func folder(for bundleID: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/AppData", isDirectory: true)
            .appendingPathComponent(bundleID, isDirectory: true)
    }

    /// The folder only gets its name once the copy is complete.
    static func isSaved(_ bundleID: String) -> Bool {
        FileManager.default.fileExists(atPath: folder(for: bundleID).appendingPathComponent("manifest.json").path)
    }

    static func delete(_ bundleID: String) {
        try? FileManager.default.removeItem(at: folder(for: bundleID))
    }

    static func takeOff(_ bundleID: String, allowShared: Bool,
                        progress: @escaping @MainActor (String, Double?) -> Void) async throws -> Outcome {
        let folder = folder(for: bundleID)
        try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        let result = try await DeviceOps.run(
            ["op": "take_off_app", "bundleId": bundleID, "dir": folder.path, "allowShared": allowShared], progress: progress)
        return (result as? [String: Any])?["shared"] as? Bool == true ? .hasSharedData : .removed
    }

    static func putBack(_ bundleID: String, progress: @escaping @MainActor (String, Double?) -> Void) async throws {
        try await DeviceOps.run(
            ["op": "restore_app_data", "bundleId": bundleID, "dir": folder(for: bundleID).path], progress: progress)
    }
}
