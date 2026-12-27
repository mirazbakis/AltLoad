import SwiftUI
import UniformTypeIdentifiers

/// Settings › Backup & Restore.
struct BackupView: View {
    @ObservedObject private var install = InstallController.shared
    @State private var file: URL?
    @State private var importing = false
    @State private var found: Backup.Contents?
    @State private var withApps = false
    @State private var restored = false
    @State private var problem: String?
    @State private var withPasswords = false
    @State private var password = ""
    @State private var again = ""
    @State private var openPassword = ""
    @State private var restoreProblem: String?
    @State private var working = false

    var body: some View {
        List {
            Section {
                Toggle(String(localized: "Include Apple ID passwords"), isOn: $withPasswords)
                    .onChange(of: withPasswords) { file = nil }
                    .disabled(working)
                if withPasswords, file == nil {
                    SecureField(String(localized: "New password for the file"), text: $password)
                    SecureField(String(localized: "Repeat the password"), text: $again)
                }
                if let file {
                    ShareLink(item: file) {
                        Label(String(localized: "Save or Share Backup"), systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button(action: make) {
                        Label(String(localized: "Back Up Now"), systemImage: "arrow.up.doc")
                    }
                    .disabled(working || withPasswords && (password.count < AccountFile.shortestPassword || password != again))
                }
            } header: {
                Text("Back up")
            } footer: {
                if withPasswords {
                    Text("Adds the passwords saved in AltLoad and your signing keys, locked with the password you choose here. At least \(AccountFile.shortestPassword) characters. It can't be recovered.")
                } else {
                    Text("Saves your settings, Apple ID emails, sources, JIT scripts, saved places and the list of your apps. Without passwords, you have to sign in again after restoring.")
                }
            }
            .auroraRow()

            Section {
                Button { importing = true } label: {
                    Label(String(localized: "Restore from a Backup"), systemImage: "arrow.down.doc")
                }
                .disabled(install.isBusy)
            } header: {
                Text("Restore")
            } footer: {
                Text("You see what's in the file before anything changes. Afterwards, sign in again and pair this iPhone if you reinstalled AltLoad.")
            }
            .auroraRow()

            Section {
                NavigationLink { AccountFileView() } label: { Label(String(localized: "Account File"), systemImage: "person.badge.key") }
            } footer: {
                Text("A separate, locked file with your Apple IDs, passwords and signing keys, for moving to another iPhone.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Backup & Restore"))
        .navigationBarTitleDisplayMode(.inline)
        .filePicker(isPresented: $importing, types: UTType.plistFiles, extensions: ["plist"]) { result in
            do {
                let contents = try Backup.read(result.get())
                withApps = false
                openPassword = ""
                found = contents
            } catch {
                problem = error.localizedDescription
            }
        }
        .sheet(item: $found) { review($0).auroraTheme() }
        .alert(String(localized: "Something went wrong"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func make() {
        working = true
        Task {
            do {
                file = try Backup.make(signIn: withPasswords ? await AccountFile.locked(with: password) : nil)
                password = ""
                again = ""
            } catch {
                problem = error.localizedDescription
            }
            working = false
        }
    }

    /// What the backup holds, before anything is changed.
    private func review(_ contents: Backup.Contents) -> some View {
        NavigationStack {
            List {
                Section {
                    if let date = contents.date {
                        LabeledContent(String(localized: "Made"), value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    LabeledContent(String(localized: "Apple IDs"), value: contents.accounts.count.formatted())
                    LabeledContent(String(localized: "Sources"), value: contents.sourceCount.formatted())
                    LabeledContent(String(localized: "Apps"), value: contents.apps.count.formatted())
                } footer: {
                    Text("Apple IDs and sources are added to the ones you have. Your other settings are replaced.")
                }
                .auroraRow()

                if !contents.apps.isEmpty {
                    Section {
                        Toggle(String(localized: "Bring back the list of apps"), isOn: $withApps)
                    } footer: {
                        Text("Only for the iPhone the backup was made on. It lets AltLoad refresh the apps it installed. It doesn't install them.")
                    }
                    .auroraRow()
                }

                if contents.signIn != nil {
                    Section {
                        SecureField(String(localized: "Password of the file"), text: $openPassword)
                    } footer: {
                        Text("Brings back your Apple ID passwords. Leave it empty to restore without them.")
                    }
                    .auroraRow()
                }

                Section {
                    Button { restore(contents) } label: {
                        Text("Restore").fontWeight(.semibold).frame(maxWidth: .infinity)
                    }
                    .disabled(working)
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Restore"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { found = nil } }
            }
            .problemAlert($restoreProblem)
            .alert(String(localized: "Restored"), isPresented: $restored) {
                Button(String(localized: "Close AltLoad")) { AppLanguage.closeApp() }
            } message: {
                Text("AltLoad has to close to use the restored settings. Open it again from the Home Screen.")
            }
        }
        .interactiveDismissDisabled(restored)
    }

    private func restore(_ contents: Backup.Contents) {
        working = true
        Task {
            defer { working = false }
            do {
                // Opened first, so a wrong password changes nothing.
                var accounts: [AccountFile.Account] = []
                if let signIn = contents.signIn, !openPassword.isEmpty {
                    accounts = try await AccountFile.open(signIn, password: openPassword)
                }
                try Backup.restore(contents, withApps: withApps)
                AccountFile.add(accounts)
                openPassword = ""
                restored = true
            } catch {
                restoreProblem = error.localizedDescription
            }
        }
    }
}
