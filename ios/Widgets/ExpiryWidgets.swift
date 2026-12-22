import SwiftUI
import WidgetKit

struct ExpiryEntry: TimelineEntry {
    let date: Date
    /// Nil when AltLoad hasn't left anything, or can't.
    let apps: [WidgetData.App]?
}

struct ExpiryProvider: TimelineProvider {
    func placeholder(in context: Context) -> ExpiryEntry { Self.sample }

    func getSnapshot(in context: Context, completion: @escaping (ExpiryEntry) -> Void) {
        let apps = WidgetData.read()?.apps
        completion(context.isPreview && apps?.isEmpty != false ? Self.sample : ExpiryEntry(date: .now, apps: apps))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ExpiryEntry>) -> Void) {
        let apps = WidgetData.read()?.apps
        // The number changes at a different hour for every app, so it's looked at every hour.
        let entries = (0..<24).map { ExpiryEntry(date: .now.addingTimeInterval(Double($0) * 3600), apps: apps) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    static let sample = ExpiryEntry(date: .now, apps: [
        .init(id: "1", name: "AltLoad", expires: .now.addingTimeInterval(6.5 * 86400), isAltLoad: true),
        .init(id: "2", name: "SideStore", expires: .now.addingTimeInterval(5.5 * 86400), isAltLoad: false),
        .init(id: "3", name: "AltStore", expires: .now.addingTimeInterval(3.5 * 86400), isAltLoad: false),
    ])
}

/// Home Screen: how long the apps still open.
struct AppsExpiryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AppsExpiry", provider: ExpiryProvider()) { AppsExpiryView(entry: $0) }
            .configurationDisplayName("Your Apps")
            .description("How many days your apps have left. Tap to refresh them.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Lock Screen: how long AltLoad itself, or the app that expires first, still opens.
struct AltLoadExpiryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AltLoadExpiry", provider: ExpiryProvider()) { NextExpiryView(entry: $0) }
            .configurationDisplayName("Days Left")
            .description("How many days AltLoad has left, or the app that expires first.")
            .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct AppsExpiryView: View {
    let entry: ExpiryEntry
    @Environment(\.widgetFamily) private var family

    private var sorted: [WidgetData.App] { (entry.apps ?? []).sorted { $0.expires < $1.expires } }
    private var room: Int { family == .systemLarge ? 10 : 4 }

    var body: some View {
        Group {
            if sorted.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "app.badge.checkmark").font(.title2).foregroundStyle(Palette.sky)
                    Text(entry.apps == nil ? "Open AltLoad once. This needs an AltLoad signed with your own Apple ID." : "Apps you install with AltLoad show up here.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if family == .systemSmall, let first = sorted.first {
                VStack(alignment: .leading, spacing: 2) {
                    Text(first.name).font(.headline).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(days(first))").font(.system(size: 52, weight: .bold, design: .rounded)).foregroundStyle(tint(first)).contentTransition(.numericText())
                    Text(first.expires < entry.date ? "Expired" : "days left").font(.caption).foregroundStyle(.white.opacity(0.7))
                    if sorted.count > 1 { Text("and \(sorted.count - 1) more").font(.caption2).foregroundStyle(.white.opacity(0.5)) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(sorted.prefix(room)) { app in
                        HStack {
                            Text(app.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(app.expires < entry.date ? "Expired" : "\(days(app)) d").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(tint(app))
                        }
                    }
                    Spacer(minLength: 0)
                    if sorted.count > room { Text("and \(sorted.count - room) more").font(.caption2).foregroundStyle(.white.opacity(0.5)) }
                }
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) { Palette.night }
        .widgetURL(URL(string: "altload://refresh"))
    }

    private func days(_ app: WidgetData.App) -> Int { WidgetData.daysLeft(until: app.expires, from: entry.date) }
    private func tint(_ app: WidgetData.App) -> Color { days(app) <= 1 ? .red : days(app) <= 2 ? .orange : Palette.sky }
}

private struct NextExpiryView: View {
    let entry: ExpiryEntry
    @Environment(\.widgetFamily) private var family

    private var app: WidgetData.App? {
        entry.apps?.first { $0.isAltLoad } ?? entry.apps?.min { $0.expires < $1.expires }
    }

    var body: some View {
        let days = app.map { WidgetData.daysLeft(until: $0.expires, from: entry.date) }
        Group {
            switch family {
            case .accessoryInline:
                if let app, let days { Text("\(app.name): \(days) days left") } else { Text(verbatim: "AltLoad") }
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text(verbatim: app?.name ?? "AltLoad").font(.headline).lineLimit(1)
                    if let app, let days { Text(app.expires < entry.date ? "Expired" : "\(days) days left") } else { Text("Open AltLoad once") }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                Gauge(value: Double(min(days ?? 0, 7)), in: 0...7) {
                    Text(verbatim: "AL")
                } currentValueLabel: {
                    Text(verbatim: days.map(String.init) ?? "–")
                }
                .gaugeStyle(.accessoryCircular)
            }
        }
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        .widgetURL(URL(string: "altload://refresh"))
    }
}
