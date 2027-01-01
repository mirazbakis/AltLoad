import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Changes to a custom IPA before it's signed: how it looks, tweaks, what's taken out
/// and its Info.plist.
struct CustomizeView: View {
    let ipa: URL
    /// What the changes are saved under: the IPA, or a store.
    private let key: URL
    private let isStore: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var options: CustomOptions
    private let saved: CustomOptions
    @State private var contents = Customization.Contents()
    @State private var loading = true
    @State private var icon: UIImage?
    @State private var iconChanged = false
    @State private var photo: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var importing: Importing?
    @State private var problem: String?
    @State private var saving = false
    @State private var exported: URL?
    @State private var exportNotes: [String] = []
    @State private var confirmDiscard = false

    private enum Importing { case tweaks, icon, preset }

    init(ipa: URL, store: URL? = nil) {
        self.ipa = ipa
        let key = store ?? ipa
        self.key = key
        isStore = store != nil
        let saved = Customization.load(for: key)
        self.saved = saved
        _options = State(initialValue: saved)
        _icon = State(initialValue: saved.hasIcon ? Customization.savedIcon(for: key) : nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if contents.encrypted {
                    Section {
                        Label("This IPA is still encrypted by the App Store, so the app won't open after signing. Use a decrypted one.", systemImage: "lock.fill")
                            .foregroundStyle(Aurora.danger)
                    }
                    .auroraRow()
                }
                identity
                tweaks
                features
                removals
                schemes
                advanced
                risky
                output
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Customize"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { if options == saved && !iconChanged { dismiss() } else { confirmDiscard = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { if save() { dismiss() } }
                        .disabled(saving)
                }
            }
            .confirmationDialog(String(localized: "Discard your changes?"), isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(String(localized: "Discard"), role: .destructive) { dismiss() }
            }
        }
        .task {
            do { contents = try await Customization.inspect(ipa) } catch { problem = error.localizedDescription }
            loading = false
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { use(image) }
                photo = nil
            }
        }
        .filePicker(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
                    types: importTypes, extensions: importExtensions, multiple: importing == .tweaks) { [importing] urls in
            do { try take(urls, as: importing) } catch { problem = error.localizedDescription }
        }
        .alert(String(localized: "Couldn't do that"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    // MARK: - Sections

    private var identity: some View {
        Section {
            HStack(spacing: 14) {
                Menu {
                    Button(String(localized: "Choose a Photo"), systemImage: "photo") { showPhotos = true }
                    Button(String(localized: "Choose a File"), systemImage: "folder") { importing = .icon }
                    let others = contents.icons.filter { !$0.title.isEmpty }
                    if !others.isEmpty {
                        Menu(String(localized: "From the App")) {
                            ForEach(others) { other in
                                Button { use(other.image) } label: {
                                    Label { Text(verbatim: other.title) } icon: { Image(uiImage: other.image) }
                                }
                            }
                        }
                    }
                    if options.hasIcon {
                        Button(String(localized: "Use the Original"), systemImage: "arrow.uturn.backward") {
                            icon = nil
                            options.hasIcon = false
                            iconChanged = true
                        }
                    }
                } label: {
                    iconPreview
                }
                .accessibilityLabel(String(localized: "Change Icon"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: options.name.isEmpty ? contents.name : options.name).font(.headline)
                    Text(verbatim: options.bundleId.isEmpty ? contents.text("CFBundleIdentifier") : options.bundleId)
                        .font(.caption).foregroundStyle(Aurora.secondaryText)
                    Text("Tap the icon to change it").font(.caption).foregroundStyle(Aurora.accent)
                }
            }
            field("Name", $options.name, contents.name)
            // A store with another ID or version wouldn't be found or updated any more.
            if !isStore {
            field("Bundle ID", $options.bundleId, contents.text("CFBundleIdentifier"), code: true)
            Button(String(localized: "Make a Second Copy"), systemImage: "plus.square.on.square") {
                let id = contents.text("CFBundleIdentifier")
                options.bundleId = "\(id).\(String(UUID().uuidString.lowercased().filter(\.isLetter).prefix(5)))"
                if options.name.isEmpty { options.name = "\(contents.name) 2" }
            }
            .disabled(contents.info.isEmpty)
            field("Version", $options.version, contents.text("CFBundleShortVersionString"), code: true)
            field("Build", $options.build, contents.text("CFBundleVersion"), code: true)
            }
        } header: {
            Text("App")
        } footer: {
            if isStore { Text("Your changes are added to every version you install. If the app stops working, undo them and install it again.") }
            else { Text("Empty fields stay as they are. A new bundle ID installs it as a separate app with its own data, uses a new App ID, and can stop notifications and sign-ins that check the ID.") }
        }
        .auroraRow()
    }

    private var iconPreview: some View {
        Group {
            if let image = icon ?? contents.icons.first(where: { $0.title.isEmpty })?.image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if loading {
                ProgressView()
            } else {
                Image(systemName: "app.dashed").font(.largeTitle).foregroundStyle(Aurora.secondaryText)
            }
        }
        .frame(width: 64, height: 64)
        .background(Aurora.raised)
        .clipShape(.rect(cornerRadius: 15, style: .continuous))
    }

    private var tweaks: some View {
        Section {
            ForEach(options.tweaks, id: \.self) { name in
                Label { Text(verbatim: name) } icon: { Image(systemName: name.hasSuffix(".dylib") ? "puzzlepiece.extension" : "shippingbox") }
            }
            .onDelete { options.tweaks.remove(atOffsets: $0) }
            .onMove { options.tweaks.move(fromOffsets: $0, toOffset: $1) }
            Button(String(localized: "Add Tweaks…"), systemImage: "plus") { importing = .tweaks }
            if !options.tweaks.isEmpty || options.replaceSubstrate {
                Picker(String(localized: "Load From"), selection: $options.useRpath) {
                    Text(verbatim: "@executable_path").tag(false)
                    Text(verbatim: "@rpath").tag(true)
                }
                Picker(String(localized: "Put In"), selection: $options.inRoot) {
                    Text(verbatim: "Frameworks").tag(false)
                    Text("App Folder").tag(true)
                }
                Toggle(String(localized: "Add to Extensions Too"), isOn: $options.intoExtensions)
                Toggle(String(localized: "Don't Open Without Them"), isOn: $options.required)
            }
            Toggle(String(localized: "Replace Substrate with ElleKit"), isOn: $options.replaceSubstrate)
        } header: {
            Text("Tweaks")
        } footer: {
            Text("Add .dylib, .deb or .zip files. They load in this order. AltLoad adds ElleKit when a tweak needs Substrate. A tweak runs with everything the app can see, so only add ones you trust.")
        }
        .auroraRow()
    }

    private var features: some View {
        Section {
            Toggle(String(localized: "File Sharing"), isOn: $options.fileSharing)
            Toggle(String(localized: "Document Browser"), isOn: $options.documentBrowser)
            Toggle(String(localized: "ProMotion"), isOn: $options.proMotion)
            Toggle(String(localized: "Game Mode"), isOn: $options.gameMode)
            Toggle(String(localized: "Full Screen on iPad"), isOn: $options.fullScreen)
            infoToggle("Allow Landscape and Portrait", "UISupportedInterfaceOrientations", .array(["Portrait", "LandscapeLeft", "LandscapeRight"].map { .string("UIInterfaceOrientation\($0)") }))
            infoToggle("Allow HTTP Connections", "NSAppTransportSecurity", .dictionary(["NSAllowsArbitraryLoads": .bool(true)]))
            infoToggle("Hide the Status Bar", "UIStatusBarHidden", .bool(true), and: ["UIViewControllerBasedStatusBarAppearance": .bool(false)])
            Picker(String(localized: "Appearance"), selection: $options.appearance) {
                Text("Don't Change").tag("")
                Text("Light").tag("Light")
                Text("Dark").tag("Dark")
                Text("Follow iOS").tag("Automatic")
            }
            Picker(String(localized: "Minimum iOS"), selection: $options.minimumOs) {
                Text("Don't Change").tag("")
                ForEach(["12.0", "13.0", "14.0", "15.0", "16.0", "17.0", "18.0"], id: \.self) { Text(verbatim: $0).tag($0) }
            }
        } header: {
            Text("Features")
        } footer: {
            Text("File Sharing shows the app's documents in Files. A lower minimum lets the app install on older iOS, but it can still close if it needs something newer.")
        }
        .auroraRow()
    }

    private var removals: some View {
        Section {
            Toggle(String(localized: "Device Restrictions"), isOn: $options.removeDeviceLimits)
            Toggle(String(localized: "URL Schemes"), isOn: $options.removeUrlSchemes)
            Toggle(String(localized: "Watch App"), isOn: $options.removeWatch)
            infoRemoval("Background Modes", "UIBackgroundModes")
            infoRemoval("Required Hardware", "UIRequiredDeviceCapabilities")
            NavigationLink {
                PickListView(title: "Files and Folders", items: contents.files.filter { $0 != "Info.plist" && $0 != contents.text("CFBundleExecutable") },
                             picked: $options.removeFiles,
                             note: "What you pick is deleted from the app. Extensions are in PlugIns. Without a framework it needs, the app won't open.")
            } label: {
                counted("Files and Folders", options.removeFiles.count)
            }
            NavigationLink {
                PickListView(title: "Loaded Libraries", items: contents.libraries.filter { !$0.hasPrefix("/System/") && !$0.hasPrefix("/usr/lib/") },
                             picked: $options.dropLibraries,
                             note: "The app stops loading what you pick, such as a tweak someone else added. If the app itself needs it, it won't open.")
            } label: {
                counted("Loaded Libraries", options.dropLibraries.count)
            }
        } header: {
            Text("Remove")
        }
        .auroraRow()
    }

    /// Links that open the app, for telling two copies of it apart.
    private var schemes: some View {
        Section {
            TextField("myapp", text: Binding(
                get: { options.addUrlSchemes.joined(separator: " ") },
                set: { options.addUrlSchemes = $0.split(whereSeparator: { " ,\n".contains($0) }).map(String.init) }))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
        } header: {
            Text("Add URL Schemes")
        } footer: {
            Text("myapp makes myapp:// open this app. Separate several with a space.")
        }
        .auroraRow()
    }

    private var advanced: some View {
        Section {
            NavigationLink {
                PlistEditorView(title: "Info.plist", original: contents.info.filter { !["CFBundleIdentifier", "CFBundleExecutable", "CFBundlePackageType"].contains($0.key) },
                                set: $options.infoSet, removed: $options.infoRemove,
                                note: "Swipe to remove a key. The switches on the previous page win over what you set here.")
            } label: {
                counted("Info.plist", options.infoSet.count + options.infoRemove.count)
            }
            NavigationLink {
                PlistEditorView(title: "Entitlements", original: [:], set: $options.entitlementsSet, removed: $options.entitlementsRemove,
                                canImport: true,
                                note: "Added to the app's signature on top of what its profile grants. iOS refuses the install if the profile doesn't allow one. To enable more on your Apple ID, use Tools › Entitlements.")
            } label: {
                counted("Entitlements", options.entitlementsSet.count + options.entitlementsRemove.count)
            }
        } header: {
            Text("Advanced")
        }
        .auroraRow()
    }

    private var risky: some View {
        Section {
            Picker(String(localized: "Liquid Glass"), selection: $options.liquidGlass) {
                Text("Don't Change").tag("")
                Text("Force On").tag("on")
                Text("Force Off").tag("off")
            }
            Toggle(String(localized: "Remove Provisioning Profile"), isOn: $options.hideProfile)
        } header: {
            Text("Risky")
        } footer: {
            Text("These can stop an app from installing or opening. Liquid Glass changes which iOS SDK the app says it was made with. Without the profile inside, AltLoad gives it to iOS separately, so the app can't find it.")
        }
        .auroraRow()
    }

    private var output: some View {
        Section {
            Button {
                Task { await export() }
            } label: {
                HStack {
                    Label(String(localized: "Make an IPA with These Changes"), systemImage: "doc.zipper")
                    if saving { Spacer(); ProgressView() }
                }
            }
            .disabled(saving || options.isEmpty)
            if let exported {
                ShareLink(item: exported) { Label { Text("Share \(exported.lastPathComponent)") } icon: { Image(systemName: "square.and.arrow.up") } }
                ForEach(exportNotes, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.footnote) }
            }
            if let preset = presetFile {
                ShareLink(item: preset) { Label(String(localized: "Share These Settings"), systemImage: "slider.horizontal.3") }
            }
            Button(String(localized: "Use Settings from a File…"), systemImage: "square.and.arrow.down.on.square") { importing = .preset }
            Button(String(localized: "Undo All Changes"), systemImage: "arrow.uturn.backward", role: .destructive) {
                options = CustomOptions()
                icon = nil
                iconChanged = true
            }
            .disabled(options.isEmpty)
        } footer: {
            Text("The IPA isn't signed, so it has to be signed before it installs. Shared settings leave out the icon, the tweak files and the app's name, ID and version.")
        }
        .auroraRow()
    }

    // MARK: - Pieces

    private func field(_ title: LocalizedStringKey, _ text: Binding<String>, _ original: String, code: Bool = false) -> some View {
        LabeledContent {
            TextField(text: text, prompt: Text(verbatim: original)) { Text(title) }
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
                .textInputAutocapitalization(code ? .never : .words)
                .keyboardType(code ? .asciiCapable : .default)
        } label: {
            Text(title)
        }
    }

    private func counted(_ title: LocalizedStringKey, _ count: Int) -> some View {
        LabeledContent { if count > 0 { Text(verbatim: "\(count)") } } label: { Text(title) }
    }

    /// A switch for something the Info.plist editor can do too.
    private func infoToggle(_ title: LocalizedStringKey, _ key: String, _ value: PlistValue, and more: [String: PlistValue] = [:]) -> some View {
        Toggle(isOn: Binding(get: { options.infoSet[key] == value }, set: { on in
            for (key, value) in more.merging([key: value], uniquingKeysWith: { $1 }) {
                options.infoSet[key] = on ? value : nil
                options.infoRemove.removeAll { $0 == key }
            }
        })) { Text(title) }
    }

    private func infoRemoval(_ title: LocalizedStringKey, _ key: String) -> some View {
        Toggle(isOn: Binding(get: { options.infoRemove.contains(key) }, set: { on in
            options.infoRemove.removeAll { $0 == key }
            if on {
                options.infoRemove.append(key)
                options.infoSet[key] = nil
            }
        })) { Text(title) }
    }

    // MARK: - Actions

    private var importExtensions: [String] {
        switch importing {
        case .icon: ["png", "jpg", "jpeg", "heic"]
        case .preset: ["plist"]
        default: ["deb", "dylib", "zip"]
        }
    }

    private var importTypes: [UTType] {
        switch importing {
        case .icon: [.image, .png, .jpeg, .heic]
        case .preset: UTType.plistFiles
        default:
            [UTType(importedAs: "org.debian.deb-archive", conformingTo: .data), UTType(importedAs: "com.apple.mach-o-dylib", conformingTo: .data)]
                + ["deb", "dylib"].flatMap { [UTType(filenameExtension: $0), UTType(filenameExtension: $0, conformingTo: .data)].compactMap { $0 } }
                + [.zip, .data]
        }
    }

    private func take(_ urls: [URL], as kind: Importing?) throws {
        for url in urls {
            if kind == .tweaks {
                let name = try Customization.addTweak(url, for: key)
                if !options.tweaks.contains(name) { options.tweaks.append(name) }
                continue
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            if kind == .icon {
                guard let image = UIImage(data: data) else { throw Customization.CustomizeError.core(String(localized: "That file isn't a picture AltLoad can read.")) }
                use(image)
            } else {
                options = try Customization.applying(preset: data, to: options)
            }
        }
    }

    private func use(_ image: UIImage) {
        icon = image
        options.hasIcon = true
        iconChanged = true
    }

    private var presetFile: URL? { Customization.presetFile(options) }

    private func save() -> Bool {
        options.bundleId = options.bundleId.trimmingCharacters(in: .whitespaces)
        if !options.bundleId.isEmpty, options.bundleId.wholeMatch(of: /[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+/) == nil {
            problem = String(localized: "The bundle ID can only have letters, numbers, dots and hyphens, like com.example.app.")
            return false
        }
        // The original ID typed in isn't a change.
        if options.bundleId == contents.text("CFBundleIdentifier") { options.bundleId = "" }
        do {
            if options != Customization.load(for: key) || iconChanged {
                try Customization.save(options, icon: iconChanged ? icon : nil, for: key)
                options = Customization.load(for: key)
                iconChanged = false
            }
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    private func export() async {
        guard save() else { return }
        saving = true
        defer { saving = false }
        do {
            (exported, exportNotes) = try await Customization.export(ipa, changes: key, name: options.name.isEmpty ? contents.name : options.name)
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Picks any number of items from a list.
private struct PickListView: View {
    let title: LocalizedStringKey
    let items: [String]
    @Binding var picked: [String]
    let note: LocalizedStringKey
    @State private var search = ""

    var body: some View {
        List {
            Section {
                let shown = items.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
                if shown.isEmpty { Text("Nothing here").foregroundStyle(Aurora.secondaryText) }
                ForEach(shown, id: \.self) { item in
                    Button {
                        if picked.contains(item) { picked.removeAll { $0 == item } } else { picked.append(item) }
                    } label: {
                        HStack {
                            Text(verbatim: item).font(.callout.monospaced()).foregroundStyle(Aurora.frost)
                            Spacer()
                            if picked.contains(item) { Image(systemName: "trash.fill").foregroundStyle(Aurora.danger) }
                        }
                    }
                    .accessibilityAddTraits(picked.contains(item) ? .isSelected : [])
                }
            } footer: {
                Text(note)
            }
            .auroraRow()
        }
        .auroraListBackground()
        .searchable(text: $search)
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Edits the keys of a property list, keeping only what's different from the original.
private struct PlistEditorView: View {
    let title: String
    let original: [String: PlistValue]
    @Binding var set: [String: PlistValue]
    @Binding var removed: [String]
    var canImport = false
    let note: LocalizedStringKey

    @State private var search = ""
    @State private var editing: Entry?
    @State private var importing = false
    @State private var failed = false

    struct Entry: Identifiable {
        var key: String
        var value: PlistValue
        var isNew = false
        var id: String { key }
    }

    private var keys: [String] {
        Array(Set(original.keys).union(set.keys).union(removed)).sorted()
            .filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            Section {
                ForEach(keys, id: \.self) { key in row(key) }
            } footer: {
                Text(note)
            }
            .auroraRow()
        }
        .auroraListBackground()
        .searchable(text: $search)
        .navigationTitle(Text(verbatim: title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if canImport {
                Button(String(localized: "Import"), systemImage: "square.and.arrow.down") { importing = true }
            }
            Button(String(localized: "Add"), systemImage: "plus") { editing = Entry(key: "", value: .string(""), isNew: true) }
        }
        .sheet(item: $editing) { entry in
            PlistValueView(entry: entry) { key, value in
                removed.removeAll { $0 == key }
                set[key] = original[key] == value ? nil : value
            }
            .auroraTheme()
        }
        .filePicker(isPresented: $importing, types: UTType.entitlementFiles, extensions: ["plist", "entitlements", "xml"]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let values = try? PropertyListDecoder().decode([String: PlistValue].self, from: data) {
                set.merge(values) { $1 }
            } else {
                failed = true
            }
        }
        .alert(String(localized: "That file isn't a property list."), isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func row(_ key: String) -> some View {
        let gone = removed.contains(key)
        return Button {
            editing = Entry(key: key, value: set[key] ?? original[key] ?? .string(""))
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: key)
                    .font(.callout.weight(.semibold))
                    .strikethrough(gone)
                    .foregroundStyle(gone ? Aurora.danger : set[key] != nil ? Aurora.accent : Aurora.frost)
                if !gone, let value = set[key] ?? original[key] {
                    Text(verbatim: value.summary).font(.caption).foregroundStyle(Aurora.secondaryText).lineLimit(2)
                }
            }
        }
        .swipeActions {
            if gone || (set[key] != nil && original[key] != nil) {
                Button(String(localized: "Undo")) {
                    set[key] = nil
                    removed.removeAll { $0 == key }
                }
            } else {
                Button(String(localized: "Remove"), role: .destructive) {
                    set[key] = nil
                    if original[key] != nil { removed.append(key) }
                }
            }
        }
    }
}

/// One key and its value. Lists and groups are edited as property list XML.
private struct PlistValueView: View {
    enum Kind: CaseIterable { case text, yesNo, number, xml }

    let entry: PlistEditorView.Entry
    let save: (String, PlistValue) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var key: String
    @State private var kind: Kind
    @State private var text: String
    @State private var isOn: Bool

    init(entry: PlistEditorView.Entry, save: @escaping (String, PlistValue) -> Void) {
        self.entry = entry
        self.save = save
        _key = State(initialValue: entry.key)
        var on = false
        switch entry.value {
        case .string(let v): _kind = State(initialValue: .text); _text = State(initialValue: v)
        case .bool(let v): _kind = State(initialValue: .yesNo); _text = State(initialValue: ""); on = v
        case .int, .real: _kind = State(initialValue: .number); _text = State(initialValue: entry.value.summary)
        default: _kind = State(initialValue: .xml); _text = State(initialValue: entry.value.xml)
        }
        _isOn = State(initialValue: on)
    }

    private var value: PlistValue? {
        switch kind {
        case .text: .string(text)
        case .yesNo: .bool(isOn)
        case .number: Int(text).map(PlistValue.int) ?? Double(text).map(PlistValue.real)
        case .xml: PlistValue(xml: text)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if entry.isNew {
                        TextField(String(localized: "Key"), text: $key)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Picker(String(localized: "Type"), selection: $kind) {
                        Text("Text").tag(Kind.text)
                        Text("Yes or No").tag(Kind.yesNo)
                        Text("Number").tag(Kind.number)
                        Text(verbatim: "XML").tag(Kind.xml)
                    }
                    if kind == .yesNo {
                        Toggle(String(localized: "Value"), isOn: $isOn)
                    } else {
                        TextField(String(localized: "Value"), text: $text, axis: .vertical)
                            .font(kind == .xml ? .footnote.monospaced() : .body)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                } footer: {
                    if kind == .xml { Text(verbatim: "<array><string>…</string></array>") }
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(Text(verbatim: entry.key))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save")) {
                        if let value { save(key.trimmingCharacters(in: .whitespaces), value) }
                        dismiss()
                    }
                    .disabled(value == nil || key.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// A store's changes. They need its IPA to look into, which is downloaded first if it isn't here.
struct CustomizeStoreView: View {
    let store: StoreApp
    @Environment(\.dismiss) private var dismiss
    @State private var ipa: URL?
    @State private var progress = 0.0
    @State private var problem: String?

    var body: some View {
        if let ipa {
            CustomizeView(ipa: ipa, store: Customization.key(for: store))
        } else {
            NavigationStack {
                VStack(spacing: 14) {
                    if let problem {
                        Text(problem).font(.footnote).multilineTextAlignment(.center)
                    } else {
                        ProgressView(value: progress).tint(Aurora.accent)
                        Text("Getting \(store.name)…").font(.footnote).foregroundStyle(Aurora.secondaryText)
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppBackground())
                .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            }
            .task {
                if let cached = StoreCatalog.newestCachedIPA(store) { ipa = cached; return }
                let install = InstallController.shared
                if install.releases[store] == nil { await install.loadCatalog(store) }
                guard let release = install.releases[store] else {
                    problem = install.catalogErrors[store] ?? String(localized: "Couldn't reach the \(store.name) source.")
                    return
                }
                do {
                    ipa = try await StoreCatalog.download(store, release) { done in Task { @MainActor in progress = done } }
                } catch { problem = error.localizedDescription }
            }
        }
    }
}
