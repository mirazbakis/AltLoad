import CryptoKit
import SwiftUI
import UIKit

/// App icons, kept on disk so they're there as soon as a list is drawn: the ones sources
/// link to, and the ones inside the IPAs AltLoad keeps.
@MainActor
final class AppIcons: ObservableObject {
    static let shared = AppIcons()
    /// Plain symbols everywhere instead of the apps' own icons.
    nonisolated static let simpleKey = "icons.simple"

    @Published private(set) var images: [String: UIImage] = [:]
    /// Asked for already, so a broken link or an IPA without an icon isn't tried on every redraw.
    private var tried: Set<String> = []

    private nonisolated static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AppIcons", isDirectory: true)

    private init() {}

    func image(_ url: URL?) -> UIImage? { url.flatMap { images[$0.absoluteString] } }

    /// The icon of an app AltLoad signed, from its IPA. Nil for the stores, whose source has one.
    func image(_ app: InstalledApp?) -> UIImage? { app.flatMap(Self.key).flatMap { images[$0] } }

    /// Runs on its own: the view that asked first can go away while others still wait for it.
    func load(_ url: URL?) {
        guard let url, images[url.absoluteString] == nil, tried.insert(url.absoluteString).inserted else { return }
        Task { await fetch(url) }
    }

    func load(_ app: InstalledApp) {
        guard let key = Self.key(app), images[key] == nil, tried.insert(key).inserted else { return }
        Task { await read(app, key) }
    }

    private func fetch(_ url: URL) async {
        let key = url.absoluteString
        if let saved = await Self.saved(key) {
            images[key] = saved
            return
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              let image = await Self.save(data, key) else {
            // Offline: the next time it's shown tries again.
            tried.remove(key)
            return
        }
        images[key] = image
    }

    private func read(_ app: InstalledApp, _ key: String) async {
        if let saved = await Self.saved(key) {
            images[key] = saved
            return
        }
        guard case .ipa(let ipa)? = app.refreshTarget else { return }
        var icon = Customization.load(from: Customization.installedFolder(for: ipa)).hasIcon ? Customization.savedIcon(for: ipa) : nil
        if icon == nil { icon = try? await Customization.inspect(ipa).icons.first?.image }
        guard let data = icon?.pngData(), let image = await Self.save(data, key) else { return }
        images[key] = image
    }

    /// Changes with the IPA and what was customized, so a new icon isn't hidden by the old one.
    private static func key(_ app: InstalledApp) -> String? {
        guard app.store == nil else { return nil }
        return "\(app.bundleID)#\(app.version)#\(app.customRevision ?? "")"
    }

    private nonisolated static func file(_ key: String) -> URL {
        folder.appendingPathComponent(SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() + ".png")
    }

    private nonisolated static func saved(_ key: String) async -> UIImage? {
        UIImage(contentsOfFile: file(key).path)
    }

    /// Made small once, or a source's 1024-pixel icons add up in long lists.
    private nonisolated static func save(_ data: Data, _ key: String) async -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        let small = await image.byPreparingThumbnail(ofSize: CGSize(width: 360, height: 360)) ?? image
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? small.pngData()?.write(to: file(key), options: .atomic)
        return small
    }
}
