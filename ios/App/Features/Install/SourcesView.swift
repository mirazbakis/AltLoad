import SwiftUI
import UniformTypeIdentifiers

/// Install › More › Sources: AltStore-format sources and their apps. Installing one
/// downloads its IPA and runs the same flow as an IPA from Files.
struct SourcesView: View {
    @StateObject private var sources = AppSources.shared
    @StateObject private var controller = InstallController.shared
    @StateObject private var pairings = PairingStore.shared
    @State private var link = ""
    @State private var adding = false
    @State private var addError: String?
    @State private var installError: String?
    @State private var importing = false
    @State private var query = ""
    @State private var selecting = false
    @State private var selected: [String] = []
    @StateObject private var queue = InstallQueue.shared

    private static let jsonTypes: [UTType] = [
        .json, UTType(filenameExtension: "json"), UTType(filenameExtension: "json", conformingTo: .data),
    ].compactMap { $0 } + [.text, .data]

    var body: some View {
        AuroraScreen {
            if searching {
                searchResults
            } else {
                browsing
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting { queueBar }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search All Sources"))
        .toolbar {
            if !sources.sources.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? String(localized: "Cancel") : String(localized: "Select")) {
                        selecting.toggle()
                        selected = []
                    }
                    .disabled(queue.isActive)
                }
            }
        }
        .navigationTitle(String(localized: "Sources"))
        .toolbarTitleDisplayMode(.inline)
        .navigationDestination(for: SourceAppRoute.self) { route in
            SourceAppView(appID: route.id, installError: $installError)
        }
        .refreshable { await sources.refresh() }
        .task {
            if sources.sources.isEmpty, !sources.urls.isEmpty { await sources.refresh() }
        }
        .alert(String(localized: "Couldn't install the app"), isPresented: Binding(get: { installError != nil }, set: { if !$0 { installError = nil } })) {
            Button(String(localized: "OK")) { installError = nil }
        } message: {
            Text(installError ?? "")
        }
        .installReview()
    }

    // MARK: - Search

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Every source's apps that match, best matches first: a name that starts with
    /// the words, then one that has them, then the developer, subtitle or bundle ID.
    private var matches: [SourceApp] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        func rank(_ app: SourceApp) -> Int? {
            let name = app.name.lowercased()
            let rest = [app.developer, app.subtitle, app.bundleIdentifier].compactMap { $0?.lowercased() }.joined(separator: " ")
            guard words.allSatisfy({ name.contains($0) || rest.contains($0) }) else { return nil }
            if name.hasPrefix(words[0]) { return 0 }
            if words.allSatisfy(name.contains) { return 1 }
            return 2
        }
        var ranked: [(app: SourceApp, rank: Int)] = []
        for app in sources.sources.flatMap(\.apps) {
            if let r = rank(app) { ranked.append((app, r)) }
        }
        ranked.sort { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            return a.app.name.localizedStandardCompare(b.app.name) == .orderedAscending
        }
        return ranked.map(\.app)
    }

    @ViewBuilder
    private var searchResults: some View {
        let found = matches
        LazyVStack(spacing: 10) {
            SectionLabel(title: "Results", trailing: "\(found.count)")
            if found.isEmpty {
                GlassCard {
                    Text(sources.sources.isEmpty
                         ? String(localized: "Add a source first, then search its apps here.")
                         : String(localized: "No app in your sources matches “\(query)”."))
                        .font(.subheadline)
                        .foregroundStyle(Aurora.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(found) { appRow($0, showSource: true) }
        }
    }

    // MARK: - Queue

    private var queueBar: some View {
        let all: [SourceApp] = sources.sources.flatMap(\.apps)
        let apps: [SourceApp] = selected.compactMap { id in all.first { $0.id == id } }
        return VStack(spacing: 6) {
            Button {
                selecting = false
                selected = []
                queue.start(apps)
            } label: {
                Label(apps.isEmpty ? String(localized: "Pick Apps to Install")
                      : apps.count == 1 ? String(localized: "Install 1 App") : String(localized: "Install \(apps.count) Apps"),
                      systemImage: "square.and.arrow.down.on.square")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle())
            .disabled(apps.isEmpty || controller.isBusy || pairings.selfPairing == nil)
            Text("They install one after another, in the order you picked them. You sign in once.")
                .font(.caption)
                .foregroundStyle(Aurora.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private func toggle(_ app: SourceApp) {
        if let i = selected.firstIndex(of: app.id) {
            selected.remove(at: i)
        } else {
            selected.append(app.id)
        }
    }

    // MARK: - Browse

    @ViewBuilder
    private var browsing: some View {
            addCard

            if !sources.updates.isEmpty {
                LazyVStack(spacing: 10) {
                    SectionLabel(title: "Updates", trailing: "\(sources.updates.count)")
                    ForEach(sources.updates) { appRow($0) }
                }
            }

            ForEach(sources.sources) { source in
                LazyVStack(spacing: 10) {
                    SectionLabel(title: LocalizedStringKey(source.name), trailing: "\(source.apps.count)")
                    if let date = sources.saved[source.url.absoluteString] {
                        Text("This source didn't answer. These are its apps from \(date.formatted(date: .abbreviated, time: .shortened)).")
                            .font(.caption)
                            .foregroundStyle(Aurora.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if source.apps.isEmpty {
                        GlassCard {
                            Text("This source lists no apps.")
                                .font(.subheadline)
                                .foregroundStyle(Aurora.secondaryText)
                        }
                    }
                    ForEach(source.apps) { appRow($0) }
                }
            }

            if !sources.urls.isEmpty {
                yourSources
            }
    }

    // MARK: - Add

    private var addCard: some View {
        CardSection(title: "Add a Source", symbol: "plus.circle.fill") {
            TextField("https://…", text: $link)
                .font(.subheadline.monospaced())
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { add(link) }
                .inputField()
            Button {
                add(link)
            } label: {
                Label(adding ? String(localized: "Checking…") : String(localized: "Add Source"), systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle())
            .disabled(adding || link.trimmingCharacters(in: .whitespaces).isEmpty)

            Button { importing = true } label: {
                Label(String(localized: "Add .json File"), systemImage: "doc.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            .disabled(adding)
            .filePicker(isPresented: $importing, types: Self.jsonTypes, extensions: ["json"]) { result in
                guard let url = try? result.get() else { return }
                adding = true
                addError = nil
                Task {
                    do { try await sources.addFile(url) } catch { addError = error.localizedDescription }
                    adding = false
                }
            }

            if let addError {
                Text(addError)
                    .font(.caption)
                    .foregroundStyle(Aurora.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let suggestions = AppSources.suggestions.filter { !sources.contains($0.url) }
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.url) { item in
                            Button {
                                add(item.url.absoluteString)
                            } label: {
                                Label(item.name, systemImage: "plus")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Aurora.frost)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Aurora.raised, in: .capsule)
                                    .overlay { Capsule().strokeBorder(Aurora.hairline, lineWidth: 1) }
                            }
                            .buttonStyle(.plain)
                            .disabled(adding)
                        }
                    }
                }
            }

            Text("Paste a source's https link, or an altstore:// or sidestore:// source link, or add a .json source file. AltLoad checks it before saving. Apps you install from a source refresh like any other app, and show Update when the source has a newer version.")
                .font(.caption)
                .foregroundStyle(Aurora.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func add(_ input: String) {
        guard !adding else { return }
        adding = true
        addError = nil
        Task {
            do {
                try await sources.add(input)
                link = ""
            } catch {
                addError = error.localizedDescription
            }
            adding = false
        }
    }

    // MARK: - Apps

    @ViewBuilder
    private func appRow(_ app: SourceApp, showSource: Bool = false) -> some View {
        if selecting {
            let order = selected.firstIndex(of: app.id)
            Button { toggle(app) } label: {
                AppBannerRow(name: app.name, detail: detail(app, showSource: showSource), iconURL: app.iconURL) {
                    ZStack {
                        Circle()
                            .strokeBorder(order == nil ? Aurora.hairline : Aurora.frost, lineWidth: 2)
                            .background(Circle().fill(order == nil ? Color.clear : Aurora.frost))
                        if let order {
                            Text("\(order + 1)")
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(.black)
                        }
                    }
                    .frame(width: 28, height: 28)
                }
            }
            .buttonStyle(.plain)
            .disabled(app.latest == nil)
            .accessibilityAddTraits(order == nil ? [] : .isSelected)
        } else {
            NavigationLink(value: SourceAppRoute(id: app.id)) {
                AppBannerRow(name: app.name, detail: detail(app, showSource: showSource), iconURL: app.iconURL) {
                    SourceInstallPill(app: app, installError: $installError)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func detail(_ app: SourceApp, showSource: Bool = false) -> String {
        var parts: [String] = []
        if let developer = app.developer, !developer.isEmpty { parts.append(developer) }
        if let version = app.latest?.version { parts.append(version) }
        // In search results apps from every source are mixed, so each says where it's from.
        if showSource, let source = sources.sources.first(where: { $0.url == app.sourceURL }) { parts.append(source.name) }
        return parts.joined(separator: " · ")
    }

    // MARK: - Your sources

    private var yourSources: some View {
        CardSection(title: "Your Sources", symbol: "list.bullet") {
            ForEach(sources.urls, id: \.absoluteString) { url in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sources.sources.first { $0.url == url }?.name ?? url.host ?? "")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Aurora.frost)
                        Text(url.absoluteString)
                            .font(.caption.monospaced())
                            .foregroundStyle(Aurora.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let error = sources.errors[url.absoluteString] {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(Aurora.danger)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    let quiet = sources.quietSources.contains(url.absoluteString)
                    Button { sources.setQuiet(url, !quiet) } label: {
                        Image(systemName: quiet ? "bell.slash" : "bell")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(String(localized: "App update notifications"))
                    .accessibilityValue(quiet ? String(localized: "Off") : String(localized: "On"))
                    Button {
                        UIPasteboard.general.string = url.absoluteString
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(String(localized: "Copy Link"))
                    Button(role: .destructive) {
                        sources.remove(url)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .tint(Aurora.danger)
                    .accessibilityLabel(String(localized: "Remove Source"))
                }
                .frame(minHeight: 44)
            }
            Text("Pull down to check your sources again.")
                .font(.caption)
                .foregroundStyle(Aurora.secondaryText)
        }
    }
}

struct SourceAppRoute: Hashable {
    let id: String
}

/// Install, Update or Installed, with the download's progress while it runs.
struct SourceInstallPill: View {
    let app: SourceApp
    @Binding var installError: String?
    @ObservedObject private var sources = AppSources.shared
    @ObservedObject private var controller = InstallController.shared
    @ObservedObject private var pairings = PairingStore.shared

    var body: some View {
        if let download = sources.download, download.appID == app.id {
            PillButton(caption: String(localized: "Downloading"), title: "\(Int(download.fraction * 100))%", prominent: false) {}
                .disabled(true)
        } else if sources.hasUpdate(app) {
            PillButton(title: String(localized: "Update")) { start() }
                .disabled(!canInstall)
        } else if sources.installed(app) != nil {
            PillButton(title: String(localized: "Reinstall"), prominent: false) { start() }
                .disabled(!canInstall)
        } else {
            PillButton(title: String(localized: "Install")) { start() }
                .disabled(!canInstall)
        }
    }

    private var canInstall: Bool {
        pairings.selfPairing != nil && !controller.isBusy && sources.download == nil && !InstallQueue.shared.isActive
    }

    private func start() {
        guard let version = app.latest else { return }
        SourceInstall.run(app, version, installError: $installError)
    }
}

enum SourceInstall {
    /// Downloads the IPA, then opens the install flow for it.
    @MainActor
    static func run(_ app: SourceApp, _ version: SourceVersion, installError: Binding<String?>) {
        Task {
            do {
                let ipa = try await AppSources.shared.downloadIPA(app, version)
                await InstallReview.shared.start(app, version, ipa: ipa)
            } catch {
                AppLog.shared.error(.install, "Couldn't download \(app.name) \(version.version): \(error.localizedDescription)")
                installError.wrappedValue = error.localizedDescription
            }
        }
    }
}

/// One app from a source: what's new, its description and every version.
struct SourceAppView: View {
    let appID: String
    @Binding var installError: String?
    @ObservedObject private var sources = AppSources.shared
    @ObservedObject private var controller = InstallController.shared
    @ObservedObject private var pairings = PairingStore.shared
    @State private var olderVersion: SourceVersion?

    private var app: SourceApp? {
        sources.sources.flatMap(\.apps).first { $0.id == appID }
    }

    var body: some View {
        AuroraScreen {
            if let app {
                content(app)
            } else {
                GlassCard {
                    Text("This app is no longer in your sources.")
                        .font(.subheadline)
                        .foregroundStyle(Aurora.secondaryText)
                }
            }
        }
        .navigationTitle(app?.name ?? "")
        .toolbarTitleDisplayMode(.inline)
        .confirmationDialog(String(localized: "Install an older version?"), isPresented: Binding(get: { olderVersion != nil }, set: { if !$0 { olderVersion = nil } }), titleVisibility: .visible, presenting: olderVersion) { version in
            Button(String(localized: "Install \(version.version)")) {
                if let app { SourceInstall.run(app, version, installError: $installError) }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { _ in
            Text("An older version may not open your data from a newer one.")
        }
    }

    @ViewBuilder
    private func content(_ app: SourceApp) -> some View {
        GlassCard(padding: 22) {
            HStack(alignment: .center, spacing: 18) {
                AppIconView(url: app.iconURL, size: 84)
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name)
                        .font(.title2.bold())
                        .foregroundStyle(Aurora.frost)
                    if let developer = app.developer {
                        Text(developer)
                            .font(.footnote)
                            .foregroundStyle(Aurora.mist)
                    }
                    Text(versionLine(app))
                        .font(.caption)
                        .foregroundStyle(Aurora.secondaryText)
                }
                Spacer(minLength: 0)
            }
        }

        if let latest = app.latest {
            if let download = sources.download, download.appID == app.id {
                ProgressView(value: download.fraction) {
                    Text("Downloading \(app.name)…").font(.footnote)
                }
                .tint(Aurora.accent)
            } else {
                GlassActionButton(title: LocalizedStringKey(primaryTitle(app, latest)), systemImage: "arrow.down.circle.fill", prominent: true) {
                    SourceInstall.run(app, latest, installError: $installError)
                }
                .disabled(pairings.selfPairing == nil || controller.isBusy || sources.download != nil)
            }
            if pairings.selfPairing == nil {
                Text("Pair this iPhone in Tools › Pair before installing.")
                    .font(.caption)
                    .foregroundStyle(Aurora.secondaryText)
            }
            if let min = latest.minOSVersion, AppSources.isNewer(min, than: UIDevice.current.systemVersion) {
                Label(String(localized: "Needs iOS \(min) or later."), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Aurora.ember)
            }

            if let notes = latest.notes, !notes.isEmpty {
                CardSection(title: "What's New", symbol: "sparkles") {
                    markdown(notes)
                }
            }
        }

        if let text = app.description ?? app.subtitle, !text.isEmpty {
            CardSection(title: "About", symbol: "info.circle.fill") {
                markdown(text)
            }
        }

        if !app.screenshots.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(app.screenshots, id: \.self) { link in
                        AsyncImage(url: link) { image in
                            image.resizable().scaledToFit()
                        } placeholder: {
                            Aurora.card.frame(width: 180)
                        }
                        .frame(height: 380)
                        .clipShape(.rect(cornerRadius: 18, style: .continuous))
                    }
                }
            }
            .accessibilityLabel(String(localized: "Screenshots"))
        }

        if let permissions = app.permissions, !permissions.isEmpty {
            CardSection(title: "Permissions", symbol: "hand.raised.fill") {
                ForEach(permissions.privacy.keys.sorted(), id: \.self) { key in
                    TwoLineRow(title: PermissionNames.privacy(key), detail: permissions.privacy[key] ?? "")
                }
                ForEach(permissions.entitlements.filter { !PermissionNames.ordinary.contains($0) }, id: \.self) { Text($0).font(.caption.monospaced()).foregroundStyle(Aurora.secondaryText) }
                Text("As the source says. AltLoad compares this with the app before installing it.")
                    .font(.caption)
                    .foregroundStyle(Aurora.secondaryText)
            }
        }

        if let latest = app.latest {
            CardSection(title: "Information", symbol: "list.bullet.rectangle") {
                InfoRow(title: "Bundle ID", value: app.bundleIdentifier, monospaced: true)
                if let size = latest.size { InfoRow(title: "Size", value: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)) }
                if let minimum = latest.minOSVersion { InfoRow(title: "Needs", value: "iOS \(minimum)") }
                if let date = latest.date { InfoRow(title: "Updated", value: String(date.prefix(10))) }
                InfoRow(title: "Source", value: sources.sources.first { $0.url == app.sourceURL }?.name ?? "")
            }
        }

        if !app.betas.isEmpty {
            CardSection(title: "Betas", symbol: "testtube.2") {
                ForEach(app.betas) { versionRow($0) }
            }
        }

        if app.versions.count > 1 {
            CardSection(title: "Versions", symbol: "clock.arrow.circlepath") {
                ForEach(app.versions.dropFirst()) { versionRow($0) }
            }
        }
    }

    private func versionRow(_ version: SourceVersion) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(version.version)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Aurora.frost)
                if let date = version.date {
                    Text(String(date.prefix(10)))
                        .font(.caption)
                        .foregroundStyle(Aurora.secondaryText)
                }
            }
            Spacer(minLength: 0)
            Button(String(localized: "Install")) { olderVersion = version }
                .font(.footnote.weight(.semibold))
                .disabled(pairings.selfPairing == nil || controller.isBusy || sources.download != nil)
        }
        .frame(minHeight: 40)
    }

    private func primaryTitle(_ app: SourceApp, _ latest: SourceVersion) -> String {
        if sources.hasUpdate(app) { return String(localized: "Update to \(latest.version)") }
        if sources.installed(app) != nil { return String(localized: "Reinstall \(latest.version)") }
        return String(localized: "Install \(latest.version)")
    }

    private func versionLine(_ app: SourceApp) -> String {
        var line = app.latest.map { String(localized: "Latest \($0.version)") } ?? ""
        if let installed = sources.installed(app) {
            line += String(localized: " · Installed \(installed.version)")
        }
        return line
    }

    /// Release notes and descriptions use Markdown; headings and lists stay as written.
    private func markdown(_ text: String) -> some View {
        let attributed = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        return Text(attributed)
            .font(.subheadline)
            .foregroundStyle(Aurora.frost)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
