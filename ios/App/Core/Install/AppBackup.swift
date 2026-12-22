import AltLoadFFI
import Foundation

/// Copies of an app's data that are made while the app stays installed. Apart from
/// `AppData`, which holds the only copy of an app that was taken off.
enum AppBackup {
    struct Info: Equatable {
        let date: Date
        let size: Int64
    }

    private static func folder(for bundleID: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AltLoad/AppBackups", isDirectory: true)
            .appendingPathComponent(bundleID, isDirectory: true)
    }

    private struct Manifest: Decodable {
        struct Entry: Decodable { let size: Int64 }
        let bundleId: String
        let entries: [Entry]
    }

    private static func manifest(in folder: URL) -> Manifest? {
        (try? Data(contentsOf: folder.appendingPathComponent("manifest.json"))).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
    }

    static func info(for bundleID: String) -> Info? {
        let folder = folder(for: bundleID)
        guard let manifest = manifest(in: folder) else { return nil }
        let date = try? folder.appendingPathComponent("manifest.json").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return Info(date: date ?? .distantPast, size: manifest.entries.reduce(0) { $0 + $1.size })
    }

    /// Returns whether the app also keeps data in an app group, which isn't in the backup.
    static func make(_ bundleID: String, progress: @escaping @MainActor (String, Double?) -> Void) async throws -> Bool {
        let folder = folder(for: bundleID)
        try FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        let result = try await DeviceOps.run(["op": "backup_app_data", "bundleId": bundleID, "dir": folder.path], progress: progress)
        return (result as? [String: Any])?["shared"] as? Bool ?? false
    }

    static func restore(_ bundleID: String, progress: @escaping @MainActor (String, Double?) -> Void) async throws {
        try await DeviceOps.run(["op": "restore_app_data", "bundleId": bundleID, "dir": folder(for: bundleID).path, "keep": true], progress: progress)
    }

    static func delete(_ bundleID: String) {
        try? FileManager.default.removeItem(at: folder(for: bundleID))
    }

    static func export(_ bundleID: String, name: String) async throws -> URL {
        let source = folder(for: bundleID).path
        let day = Date.now.formatted(.iso8601.year().month().day())
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        let zip = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe) Data \(day).zip")
        return try await Task.detached(priority: .userInitiated) {
            if let failed = altload_zip(source, zip.path) {
                defer { altload_string_free(failed) }
                throw BackupError.core(String(cString: failed))
            }
            return zip
        }.value
    }

    /// Takes a backup made by `export`. One of another app is refused.
    static func `import`(_ zip: URL, for bundleID: String) async throws {
        let target = folder(for: bundleID)
        try await Task.detached(priority: .userInitiated) {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: work) }
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            guard altload_unzip(zip.path, work.path) == 0, let manifest = manifest(in: work) else { throw BackupError.notABackup }
            guard manifest.bundleId == bundleID else { throw BackupError.otherApp(manifest.bundleId) }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: work, to: target)
        }.value
    }

    enum BackupError: LocalizedError {
        case notABackup, otherApp(String), core(String)
        var errorDescription: String? {
            switch self {
            case .notABackup: String(localized: "That .zip isn't a backup of an app's data.")
            case .otherApp(let id): String(localized: "That backup belongs to \(id).")
            case .core(let message): message
            }
        }
    }
}
