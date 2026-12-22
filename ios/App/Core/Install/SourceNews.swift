import Foundation

/// A news item from a source (the `news` list of an AltStore-format source).
struct SourceNews: Identifiable, Equatable, Sendable {
    let sourceURL: URL
    let sourceName: String
    let identifier: String
    let title: String
    let caption: String?
    let date: Date?
    let tintColor: String?
    let imageURL: URL?
    let link: URL?
    /// The bundle ID of the app it's about.
    let appID: String?

    var id: String { "\(sourceURL.absoluteString)#\(identifier)" }
}

/// News from AltLoad's own source and the ones the user added, newest first.
@MainActor
final class NewsFeed: ObservableObject {
    static let shared = NewsFeed()

    static let ownSource = URL(string: "https://raw.githubusercontent.com/mirazbakis/AltLoad/main/source.json")!

    /// AltLoad's own source, for its news and its apps, even when it isn't added.
    @Published private(set) var own: AppSource?
    @Published private(set) var loading = false
    @Published private var readIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "news.read") ?? [])
    private var checked: Date?

    private init() {}

    var items: [SourceNews] {
        let added = AppSources.shared.sources
        let mine = own.map { mine in added.contains { AppSources.sameSource($0.url, mine.url) } ? [] : [mine] } ?? []
        return Self.sorted((mine + added).flatMap(\.news))
    }

    nonisolated static func sorted(_ news: [SourceNews]) -> [SourceNews] {
        news.sorted { ($0.date ?? .distantPast, $1.title) > ($1.date ?? .distantPast, $0.title) }
    }

    /// Old news of a source added today isn't new to anyone.
    var unread: Int {
        let since = Date.now.addingTimeInterval(-30 * 24 * 60 * 60)
        return items.filter { !readIDs.contains($0.id) && ($0.date ?? .distantPast) > since }.count
    }

    func isUnread(_ item: SourceNews) -> Bool { !readIDs.contains(item.id) }

    func markAllRead() {
        let ids = Set(items.map(\.id))
        guard !ids.isSubset(of: readIDs) else { return }
        readIDs.formUnion(ids)
        UserDefaults.standard.set(Array(readIDs), forKey: "news.read")
    }

    /// The app a news item is about, in the source that has the news.
    func app(for item: SourceNews) -> SourceApp? {
        guard let id = item.appID else { return nil }
        return (AppSources.shared.sources + [own].compactMap { $0 })
            .first { $0.url == item.sourceURL }?.apps.first { $0.bundleIdentifier.caseInsensitiveCompare(id) == .orderedSame }
    }

    func load(force: Bool = false) async {
        if !force, let checked, Date.now.timeIntervalSince(checked) < 30 * 60 { return }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        async let mine = try? AppSources.fetch(Self.ownSource)
        if force || (AppSources.shared.sources.isEmpty && !AppSources.shared.urls.isEmpty) { await AppSources.shared.refresh() }
        if let mine = await mine {
            own = mine
            checked = .now
        }
    }
}

extension SourceNews {
    /// "2026-12-22", with or without a time.
    static func date(from text: String?) -> Date? {
        guard let text else { return nil }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
        return try? Date(String(text.prefix(10)), strategy: .iso8601.year().month().day())
    }

    /// Red, green and blue from "#4C8DFF" or "4C8DFF".
    static func rgb(_ hex: String?) -> (Double, Double, Double)? {
        guard let hex = hex?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return (Double(value >> 16 & 0xff) / 255, Double(value >> 8 & 0xff) / 255, Double(value & 0xff) / 255)
    }
}
