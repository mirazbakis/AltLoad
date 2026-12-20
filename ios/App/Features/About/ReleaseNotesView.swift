import SwiftUI

/// About › Release Notes: what changed in each version, as written on GitHub.
struct ReleaseNotesView: View {
    private struct Release: Decodable, Identifiable {
        let tagName: String
        let body: String?
        let publishedAt: Date?
        let htmlURL: URL
        var id: String { tagName }

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name", body, publishedAt = "published_at", htmlURL = "html_url"
        }
    }

    @State private var releases: [Release] = []
    @State private var failed = false
    private let current = UpdateChecker.shared.currentVersion

    var body: some View {
        AuroraScreen {
            if failed {
                GlassCard(tint: Aurora.danger) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Couldn't load the release notes.").font(.subheadline)
                        GlassActionButton(title: "Try Again", systemImage: "arrow.clockwise", prominent: true) { Task { await load() } }
                    }
                }
            } else if releases.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            }
            ForEach(releases) { release in
                VStack(spacing: 10) {
                    SectionLabel(title: LocalizedStringKey(title(release)), trailing: version(release) == current ? String(localized: "Installed") : nil)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(lines(release).enumerated()), id: \.offset) { _, line in
                                Text(line.text).font(line.heading ? .headline : .subheadline)
                                    .foregroundStyle(line.heading ? Aurora.frost : Aurora.mist)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Link(String(localized: "Open on GitHub"), destination: release.htmlURL).font(.footnote.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .navigationTitle(String(localized: "Release Notes"))
        .toolbarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func version(_ release: Release) -> String {
        release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
    }

    private func title(_ release: Release) -> String {
        guard let date = release.publishedAt else { return version(release) }
        return "\(version(release)) · \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    private func lines(_ release: Release) -> [(text: AttributedString, heading: Bool)] {
        (release.body ?? "").split(whereSeparator: \.isNewline).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("<!--") else { return nil }
            let heading = line.hasPrefix("#")
            if heading { line = line.trimmingCharacters(in: CharacterSet(charactersIn: "# ")) }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { line = "• " + line.dropFirst(2) }
            return ((try? AttributedString(markdown: line)) ?? AttributedString(line), heading)
        }
    }

    private func load() async {
        failed = false
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let url = URL(string: "https://api.github.com/repos/mirazbakis/AltLoad/releases?per_page=20")!
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let loaded = try? decoder.decode([Release].self, from: data) else {
            failed = releases.isEmpty
            return
        }
        releases = loaded
    }
}
