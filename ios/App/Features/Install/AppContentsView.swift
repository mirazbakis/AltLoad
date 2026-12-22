import SwiftUI

/// What's inside an IPA: what it says about itself, its signature and its files.
struct AppContentsView: View {
    let ipa: URL
    @State private var contents: AppContents?
    @State private var query = ""
    @State private var problem: String?
    @State private var opened: OpenedFile?

    var body: some View {
        List {
            if let contents {
                if query.isEmpty { about(contents) }
                files(contents)
            } else {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Reading the app…").foregroundStyle(Aurora.secondaryText)
                    }
                }
                .auroraRow()
            }
        }
        .auroraListBackground()
        .searchable(text: $query, prompt: Text("Search its files"))
        .navigationTitle(String(localized: "Inside the App"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard contents == nil else { return }
            do { contents = try await AppContents.read(ipa) } catch { problem = error.localizedDescription }
        }
        .sheet(item: $opened) { FileViewer(file: $0.url).auroraTheme() }
        .problemAlert($problem)
    }

    @ViewBuilder
    private func about(_ contents: AppContents) -> some View {
        Section {
            LabeledContent(String(localized: "Bundle ID"), value: contents.bundleId)
            LabeledContent(String(localized: "Version"), value: contents.build.isEmpty ? contents.version : "\(contents.version) (\(contents.build))")
            if !contents.minimum.isEmpty { LabeledContent(String(localized: "Needs"), value: "iOS \(contents.minimum)") }
            LabeledContent(String(localized: "Extensions"), value: contents.extensions.formatted())
            Button("Info.plist") { open("Info.plist") }
        }
        .textSelection(.enabled)
        .auroraRow()
        PermissionSections(contents: contents)
        if !contents.libraries.isEmpty {
            Section {
                DisclosureGroup(String(localized: "Libraries it loads (\(contents.libraries.count))")) {
                    ForEach(contents.libraries, id: \.self) { Text($0).font(.caption.monospaced()).lineLimit(2).truncationMode(.middle) }
                }
            }
            .auroraRow()
        }
    }

    private func files(_ contents: AppContents) -> some View {
        let found = query.isEmpty ? contents.files : contents.files.filter { $0.path.localizedCaseInsensitiveContains(query) }
        // Big games have tens of thousands of files.
        return Section {
            ForEach(found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }.prefix(400)) { file in
                Button { open(file.path) } label: {
                    HStack {
                        Text(file.path).font(.caption.monospaced()).foregroundStyle(Aurora.frost).lineLimit(2).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)).font(.caption).foregroundStyle(Aurora.secondaryText)
                    }
                }
            }
        } header: {
            Text("Files (\(found.count))")
        } footer: {
            if found.count > 400 { Text("Only the first 400 are shown. Search to find the others.") }
        }
        .auroraRow()
    }

    private func open(_ path: String) {
        Task {
            do { opened = OpenedFile(url: try await AppContents.extract(path, from: ipa)) } catch { problem = error.localizedDescription }
        }
    }
}

struct OpenedFile: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
}

/// Text, property lists and pictures; anything else can only be shared.
struct FileViewer: View {
    let file: URL
    var canShare = true
    @Environment(\.dismiss) private var dismiss
    @State private var text: String?
    @State private var image: UIImage?
    @State private var loaded = false

    private static let longest = 200_000

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit().padding()
                } else if let text {
                    ScrollView {
                        Text(text).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
                    }
                } else if loaded {
                    ContentUnavailableView(String(localized: "Can't be shown here"), systemImage: "doc", description: Text("Share it to open it in another app."))
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle(file.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                if canShare { ToolbarItem(placement: .primaryAction) { ShareLink(item: file) } }
            }
        }
        .task {
            let (words, picture) = await Self.read(file)
            text = words
            image = picture
            loaded = true
        }
    }

    private static func read(_ file: URL) async -> (String?, UIImage?) {
        await Task.detached(priority: .userInitiated) {
            guard let handle = try? FileHandle(forReadingFrom: file) else { return (nil, nil) }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: 20 << 20) else { return (nil, nil) }
            if let picture = UIImage(data: data) { return (nil, picture) }
            if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil), JSONSerialization.isPropertyListRoot(plist),
               let xml = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                return (String(decoding: xml.prefix(longest), as: UTF8.self), nil)
            }
            guard !data.contains(0), let words = String(data: data.prefix(longest), encoding: .utf8) else { return (nil, nil) }
            return (words, nil)
        }.value
    }
}

private extension JSONSerialization {
    /// A bare word also parses as an old-style property list.
    static func isPropertyListRoot(_ value: Any) -> Bool { value is [String: Any] || value is [Any] }
}
