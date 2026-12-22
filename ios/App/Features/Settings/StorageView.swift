import SwiftUI

/// Settings › Downloaded IPAs: the copies AltLoad keeps to refresh apps without downloading
/// them again.
struct StorageView: View {
    @ObservedObject private var controller = InstallController.shared
    @State private var files: [IPAFile] = []
    @State private var deleting: IPAFile?
    @State private var inspecting: OpenedFile?

    struct IPAFile: Identifiable {
        let url: URL
        let size: Int64
        let date: Date
        /// The app that's refreshed with it.
        let usedBy: String?
        var id: URL { url }
        var name: String {
            url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "Imported-", with: "")
        }
    }

    var body: some View {
        List {
            Section {
                if files.isEmpty {
                    Text("Nothing downloaded yet.").foregroundStyle(Aurora.secondaryText)
                }
                ForEach(files) { file in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(file.name).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
                            Text(detail(file)).font(.caption).foregroundStyle(Aurora.secondaryText)
                        }
                        Spacer(minLength: 0)
                        Button { inspecting = OpenedFile(url: file.url) } label: { Image(systemName: "doc.text.magnifyingglass") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(String(localized: "Look Inside"))
                        ShareLink(item: file.url) { Image(systemName: "square.and.arrow.up") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(String(localized: "Share IPA"))
                    }
                    .swipeActions {
                        Button(String(localized: "Delete"), role: .destructive) {
                            if file.usedBy == nil { remove(file) } else { deleting = file }
                        }
                        .disabled(controller.isBusy)
                    }
                }
            } header: {
                if !files.isEmpty {
                    Text(ByteCountFormatter.string(fromByteCount: files.reduce(0) { $0 + $1.size }, countStyle: .file))
                }
            } footer: {
                Text("AltLoad signs these again when an app needs more than a new profile. Swipe to delete one.")
            }
            .auroraRow()

            if files.contains(where: { $0.usedBy == nil }) {
                Section {
                    Button(String(localized: "Delete Unused IPAs"), role: .destructive) {
                        files.filter { $0.usedBy == nil }.forEach(remove)
                    }
                    .disabled(controller.isBusy)
                }
                .auroraRow()
            }

            Section {
                NavigationLink { StorageExplorerView() } label: { Text("Browse AltLoad's Files") }
            }
            .auroraRow()
        }
        .navigationDestination(item: $inspecting) { AppContentsView(ipa: $0.url) }
        .auroraListBackground()
        .navigationTitle(String(localized: "Downloaded IPAs"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .alert(String(localized: "Delete this IPA?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { file in
            Button(String(localized: "Delete"), role: .destructive) { remove(file) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { file in
            Text("\(file.usedBy ?? "") uses it. The app stays on this iPhone, but AltLoad may need the IPA again to refresh it.")
        }
    }

    private func detail(_ file: IPAFile) -> String {
        let size = ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)
        guard let app = file.usedBy else { return String(localized: "\(size) · not used") }
        return String(localized: "\(size) · used by \(app)")
    }

    private func load() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let found = (try? FileManager.default.contentsOfDirectory(at: StoreCatalog.cacheDirectory, includingPropertiesForKeys: Array(keys))) ?? []
        files = found.filter { $0.pathExtension == "ipa" }.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            let user = controller.apps.first { app in
                if let file = app.ipaFile { return file == url.lastPathComponent }
                return app.store.flatMap { StoreCatalog.newestCachedIPA($0) }?.lastPathComponent == url.lastPathComponent
            }
            return IPAFile(url: url, size: Int64(values?.fileSize ?? 0), date: values?.contentModificationDate ?? .distantPast, usedBy: user?.name)
        }
        .sorted { $0.size > $1.size }
    }

    private func remove(_ file: IPAFile) {
        try? FileManager.default.removeItem(at: file.url)
        if file.usedBy == nil { Customization.remove(for: file.url) }
        load()
    }
}

/// Settings › Refreshing › Refresh History.
struct RefreshHistoryView: View {
    @ObservedObject private var history = RefreshHistory.shared

    var body: some View {
        List {
            Section {
                if history.entries.isEmpty {
                    Text("Nothing has been refreshed yet.").foregroundStyle(Aurora.secondaryText)
                }
                ForEach(history.entries) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: entry.problem == nil ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(entry.problem == nil ? Aurora.success : Aurora.danger)
                            .accessibilityLabel(entry.problem == nil ? String(localized: "Worked") : String(localized: "Failed"))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.app).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
                            Text(entry.date.formatted(date: .abbreviated, time: .shortened) + " · " + (entry.automatic ? String(localized: "Automatic") : String(localized: "By hand")))
                                .font(.caption)
                                .foregroundStyle(Aurora.secondaryText)
                            if let problem = entry.problem {
                                Text(problem).font(.caption).foregroundStyle(Aurora.secondaryText).lineLimit(6).textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Refresh History"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(String(localized: "Clear")) { history.clear() }.disabled(history.entries.isEmpty)
        }
    }
}
