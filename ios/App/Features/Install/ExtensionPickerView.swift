import SwiftUI

/// Which of a custom IPA's extensions stay in it. The rest is taken out when it's signed,
/// the same way as with Customize › Files and Folders.
struct ExtensionPickerView: View {
    let ipa: URL
    let extensions: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var options: CustomOptions
    @State private var problem: String?

    init(ipa: URL, extensions: [String]) {
        self.ipa = ipa
        self.extensions = extensions
        _options = State(initialValue: Customization.load(for: ipa))
    }

    /// The extensions in an IPA's list of files: "PlugIns/Widget.appex".
    static func find(in files: [String]) -> [String] {
        files.filter { $0.hasSuffix(".appex") && ($0.hasPrefix("PlugIns/") || $0.hasPrefix("Extensions/")) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(extensions, id: \.self) { path in
                        Toggle(isOn: keeps(path)) {
                            Text(verbatim: ((path as NSString).lastPathComponent as NSString).deletingPathExtension)
                        }
                    }
                } footer: {
                    Text("Extensions are widgets, share sheets and keyboards. Each one you keep can use an App ID.")
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Choose Extensions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(String(localized: "Done"), action: save) }
            }
            .problemAlert($problem)
        }
        .presentationDetents([.medium, .large])
    }

    private func keeps(_ path: String) -> Binding<Bool> {
        Binding(get: { !options.removeFiles.contains(path) }, set: { keep in
            options.removeFiles.removeAll { $0 == path }
            if !keep { options.removeFiles.append(path) }
        })
    }

    private func save() {
        do {
            if options != Customization.load(for: ipa) { try Customization.save(options, icon: nil, for: ipa) }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
