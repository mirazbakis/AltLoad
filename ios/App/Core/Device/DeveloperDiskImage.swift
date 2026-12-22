import Foundation

/// The cryptex Developer Disk Image iOS 17+ needs for JIT and location simulation.
/// Downloaded once into Application Support; the device personalises and mounts it.
enum DeveloperDiskImage {
    /// The same files in three places, as some networks block one of them.
    private static let bases = [
        "https://github.com/doronz88/DeveloperDiskImage/raw/refs/heads/main/PersonalizedImages/Xcode_iOS_DDI_Cryptex/",
        "https://raw.githubusercontent.com/doronz88/DeveloperDiskImage/main/PersonalizedImages/Xcode_iOS_DDI_Cryptex/",
        "https://cdn.jsdelivr.net/gh/doronz88/DeveloperDiskImage@main/PersonalizedImages/Xcode_iOS_DDI_Cryptex/",
    ]

    /// Read by idevice's Cryptex1 loader: the manifest, then the files it names.
    private static let files = [
        "BuildManifest.plist",
        "Image.dmg",
        "Image.dmg.trustcache",
        "Image.dmg.cryptex_info",
        "Image.dmg.root_hash",
    ]

    static var directory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DeveloperDiskImage", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var isDownloaded: Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    /// Downloads whatever is missing and returns the folder.
    static func ensureDownloaded(progress: @escaping @MainActor (String, Double?) -> Void = { _, _ in }) async throws -> URL {
        let dir = directory
        let missing = files.filter { !FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
        for (index, name) in missing.enumerated() {
            await progress(String(localized: "Downloading the Developer Disk Image (\(index + 1) of \(missing.count))…"), nil)
            let temp = try await download(name)
            let destination = dir.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temp, to: destination)
        }
        return dir
    }

    private static func download(_ name: String) async throws -> URL {
        var problem: Error = DDIError.http(name, 0)
        for base in bases {
            guard let url = URL(string: base + name) else { continue }
            do {
                let (temp, response) = try await URLSession.shared.download(from: url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw DDIError.http(name, http.statusCode) }
                return temp
            } catch {
                try Task.checkCancellation()
                AppLog.shared.error(.app, "\(name) didn't download from \(url.host() ?? "?"): \(error.localizedDescription)")
                problem = error
            }
        }
        throw problem
    }

    /// Deletes the downloaded files, e.g. after an iOS update needs a newer image.
    static func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    enum DDIError: LocalizedError {
        case http(String, Int)

        var errorDescription: String? {
            switch self {
            case .http(let name, let code): String(localized: "Couldn't download \(name) (HTTP \(code)).")
            }
        }
    }
}
