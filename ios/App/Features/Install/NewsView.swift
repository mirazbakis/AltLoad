import SwiftUI

/// News from the sources: a card each, in the colour its source gave it.
struct NewsView: View {
    @ObservedObject private var feed = NewsFeed.shared
    @ObservedObject private var sources = AppSources.shared
    @State private var installError: String?
    /// Which cards were new when the screen opened; they're marked read right away.
    @State private var fresh: Set<String> = []

    private var loading: Bool { feed.loading || sources.loading }

    var body: some View {
        AuroraScreen {
            if feed.items.isEmpty {
                GlassCard {
                    HStack(spacing: 14) {
                        if loading { ProgressView() }
                        Text(loading ? String(localized: "Loading the news…") : String(localized: "No news right now. News from the sources you add shows up here."))
                            .font(.subheadline)
                            .foregroundStyle(Aurora.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(feed.items) { item in
                NewsCard(item: item, isNew: fresh.contains(item.id), installError: $installError)
            }
        }
        .navigationTitle(String(localized: "News"))
        .toolbarTitleDisplayMode(.inline)
        .refreshable { await feed.load(force: true) }
        .task {
            await feed.load()
            seen()
        }
        .onChange(of: feed.items) { seen() }
        .alert(String(localized: "Couldn't install the app"), isPresented: Binding(get: { installError != nil }, set: { if !$0 { installError = nil } })) {
            Button(String(localized: "OK")) { installError = nil }
        } message: {
            Text(installError ?? "")
        }
    }

    private func seen() {
        fresh.formUnion(feed.items.filter(feed.isUnread).map(\.id))
        feed.markAllRead()
    }
}

struct NewsCard: View {
    let item: SourceNews
    var isNew = false
    @Binding var installError: String?
    @Environment(\.openURL) private var openURL
    @State private var pictureFailed = false

    private var tint: Color {
        SourceNews.rgb(item.tintColor).map { Color(red: $0.0, green: $0.1, blue: $0.2) } ?? Aurora.accentDeep
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image = item.imageURL, !pictureFailed {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: image) { phase in
                            switch phase {
                            case .success(let picture): picture.resizable().scaledToFill()
                            // A card without its picture is better than an empty box.
                            case .failure: Color.clear.onAppear { pictureFailed = true }
                            default: tint.opacity(0.35)
                            }
                        }
                    }
                    .clipped()
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    if isNew { Circle().fill(Aurora.sky).frame(width: 8, height: 8).accessibilityLabel(String(localized: "New")) }
                    Text(item.sourceName).fontWeight(.semibold)
                    Spacer(minLength: 8)
                    if let date = item.date { Text(date.formatted(date: .abbreviated, time: .omitted)) }
                }
                .font(.caption)
                .foregroundStyle(Aurora.secondaryText)
                Text(item.title)
                    .font(.title3.bold())
                    .foregroundStyle(Aurora.frost)
                    .fixedSize(horizontal: false, vertical: true)
                if let caption = item.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.subheadline)
                        .foregroundStyle(Aurora.mist)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let app = NewsFeed.shared.app(for: item) {
                    HStack(spacing: 12) {
                        AppIconView(url: app.iconURL, size: 40)
                        Text(app.name).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
                        Spacer(minLength: 8)
                        SourceInstallPill(app: app, installError: $installError)
                    }
                    .padding(.top, 4)
                }
                if let link = item.link {
                    Button { openURL(link) } label: {
                        Label(String(localized: "Read More"), systemImage: "arrow.up.right")
                            .font(.footnote.weight(.semibold))
                            .frame(minHeight: 32)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Aurora.sky)
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.16))
        .cardSurface()
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
    }
}
