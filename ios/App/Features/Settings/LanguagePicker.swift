import SwiftUI

/// AltLoad's language, picked from a list that can be searched. Used by the welcome screen
/// and Settings. iOS reads the language when an app starts, so AltLoad has to be opened again.
struct LanguagePicker: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var install = InstallController.shared
    @State private var language = AppLanguage.current
    @State private var search = ""
    @State private var changed = false

    /// Found by its own name and by its name in the language on screen.
    private var found: [(code: String, name: String)] {
        guard !search.isEmpty else { return AppLanguage.all }
        return AppLanguage.all.filter {
            $0.name.localizedStandardContains(search) || (Locale.current.localizedString(forIdentifier: $0.code) ?? "").localizedStandardContains(search)
        }
    }

    var body: some View {
        List {
            if search.isEmpty { Section { row("", String(localized: "Same as iPhone"), nil) }.auroraRow() }
            Section {
                ForEach(found, id: \.code) { item in
                    row(item.code, item.name, Locale.current.localizedString(forIdentifier: item.code))
                }
            }
            .auroraRow()
        }
        .auroraListBackground()
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle(String(localized: "Language"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(String(localized: "Close AltLoad?"), isPresented: $changed) {
            Button(String(localized: "Close AltLoad")) { AppLanguage.closeApp() }
                .disabled(install.isBusy)
            Button(String(localized: "Later"), role: .cancel) { dismiss() }
        } message: {
            Text("The language changes the next time AltLoad opens.")
        }
    }

    private func row(_ code: String, _ name: String, _ translated: String?) -> some View {
        Button {
            guard code != language else { return dismiss() }
            language = code
            AppLanguage.current = code
            changed = true
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).foregroundStyle(Aurora.frost)
                    if let translated, translated.caseInsensitiveCompare(name) != .orderedSame {
                        Text(verbatim: translated).font(.caption).foregroundStyle(Aurora.secondaryText)
                    }
                }
                Spacer()
                if code == language { Image(systemName: "checkmark").foregroundStyle(Aurora.accent) }
            }
        }
        .accessibilityAddTraits(code == language ? .isSelected : [])
    }
}
