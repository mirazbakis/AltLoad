import SwiftUI

/// Settings › Downloaded IPAs › Browse Files: AltLoad's own folder.
struct StorageExplorerView: View {
    var folder: URL = URL(fileURLWithPath: NSHomeDirectory())
    var isTop = true

    private struct Entry: Identifiable {
        let url: URL
        let isFolder: Bool
        let size: Int64
        var id: URL { url }
    }

    @State private var entries: [Entry] = []
    @State private var opened: OpenedFile?
    @State private var deleting: Entry?

    var body: some View {
        List {
            Section {
                if entries.isEmpty { Text("This folder is empty.").foregroundStyle(Aurora.secondaryText) }
                ForEach(entries) { entry in
                    if entry.isFolder {
                        NavigationLink { StorageExplorerView(folder: entry.url, isTop: false) } label: { row(entry) }
                    } else {
                        Button { opened = OpenedFile(url: entry.url) } label: { row(entry) }
                            .disabled(Self.isSecret(entry.url))
                            .swipeActions {
                                if Self.canDelete(entry.url) {
                                    Button(String(localized: "Delete"), role: .destructive) { deleting = entry }
                                }
                            }
                    }
                }
            } footer: {
                if isTop {
                    Text("Everything AltLoad keeps on this iPhone. Only caches can be deleted here. Files with your keys and sign-in are locked; use the export options for those.")
                }
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(isTop ? String(localized: "AltLoad's Files") : folder.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $opened) { FileViewer(file: $0.url).auroraTheme() }
        .alert(String(localized: "Delete \(deleting?.url.lastPathComponent ?? "")?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { entry in
            Button(String(localized: "Delete"), role: .destructive) {
                try? FileManager.default.removeItem(at: entry.url)
                Task { await load() }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private func row(_ entry: Entry) -> some View {
        HStack(spacing: 12) {
            Image(systemName: entry.isFolder ? "folder.fill" : Self.isSecret(entry.url) ? "lock.doc.fill" : "doc")
                .foregroundStyle(Aurora.accent)
                .frame(width: 26)
            Text(entry.url.lastPathComponent).foregroundStyle(Aurora.frost).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file)).font(.caption).foregroundStyle(Aurora.secondaryText)
        }
    }

    private func load() async {
        let folder = folder
        entries = await Task.detached(priority: .userInitiated) {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey]
            let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
            return found.map { url in
                let values = try? url.resourceValues(forKeys: keys)
                let isFolder = values?.isDirectory ?? false
                return Entry(url: url, isFolder: isFolder, size: isFolder ? Self.size(of: url) : Int64(values?.fileSize ?? 0))
            }
            .sorted { $0.size > $1.size }
        }.value
    }

    private nonisolated static func size(of folder: URL) -> Int64 {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        return all.reduce(0) { $0 + Int64((($1 as? URL)?.resourceFileSize) ?? 0) }
    }

    /// The path below AltLoad's folder. /var and /private/var are the same place.
    private static func inside(_ url: URL) -> String {
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
        let path = url.resolvingSymlinksInPath().path
        return path.hasPrefix(home + "/") ? String(path.dropFirst(home.count + 1)) : path
    }

    static func canDelete(_ url: URL) -> Bool {
        let path = inside(url)
        return !InstallController.shared.isBusy && !path.hasSuffix(".ipa") && (path.hasPrefix("Library/Caches/") || path.hasPrefix("tmp/"))
    }

    /// Signing keys, the Apple session, certificates and pairing files let someone act as the user.
    static func isSecret(_ url: URL) -> Bool {
        let path = inside(url).lowercased()
        if ["p12", "pem", "key", "mobiledevicepairing"].contains(url.pathExtension.lowercased()) { return true }
        return ["/signing/", "/session/", "/signin", "/pickedcertificates", "/anisette", "/pairing", "friend-signing", "altload-signin", "signing-", "altload-account"]
            .contains { ("/" + path).contains($0) }
    }
}

private extension URL {
    var resourceFileSize: Int? { (try? resourceValues(forKeys: [.fileSizeKey]))?.fileSize }
}
