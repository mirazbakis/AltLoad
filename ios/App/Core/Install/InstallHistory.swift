import Foundation

/// Every version that was installed, to go back to one.
@MainActor
final class InstallHistory: ObservableObject {
    static let shared = InstallHistory()

    struct Entry: Codable, Identifiable, Equatable {
        var id = UUID()
        let name: String
        let bundleID: String
        let version: String
        let date: Date
        let store: String?
        /// The IPA in the cache, which may be gone by now.
        let ipaFile: String?
        /// The source app it came from.
        let sourceApp: String?
    }

    enum Way {
        case store(StoreApp)
        case file(URL)
        case source(SourceApp, SourceVersion)
    }

    @Published private(set) var entries: [Entry]
    private static let key = "install.history"

    private init() {
        entries = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// Called after an install. A refresh of the same version isn't a new entry.
    func note(_ app: InstalledApp) {
        if let last = entries.first(where: { $0.bundleID == app.bundleID }), last.version == app.version { return }
        entries.insert(Entry(name: app.name, bundleID: app.bundleID, version: app.version, date: .now, store: app.channel,
                             ipaFile: app.ipaFile, sourceApp: app.store == nil ? AppSources.shared.sourceApp(for: app)?.id : nil), at: 0)
        entries = Array(entries.prefix(150))
        save()
    }

    func remove(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clear() {
        entries = []
        save()
    }

    /// How this version can be installed again, or nil when it's nowhere to be found.
    func way(_ entry: Entry) -> Way? {
        if let store = entry.store.flatMap(StoreApp.init(rawValue:)) { return .store(store) }
        if let name = entry.ipaFile {
            let file = StoreCatalog.cacheDirectory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: file.path) { return .file(file) }
        }
        guard let app = AppSources.shared.sources.flatMap(\.apps).first(where: { $0.id == entry.sourceApp }),
              let version = (app.versions + app.betas).first(where: { $0.version == entry.version }) else { return nil }
        return .source(app, version)
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}
