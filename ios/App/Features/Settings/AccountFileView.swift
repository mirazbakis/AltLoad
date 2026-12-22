import SwiftUI
import UniformTypeIdentifiers

/// Settings › Backup & Restore › Account File.
struct AccountFileView: View {
    @State private var password = ""
    @State private var again = ""
    @State private var understood = false
    @State private var working = false
    @State private var shared: SharedFiles?
    @State private var importing = false
    @State private var picked: URL?
    @State private var openPassword = ""
    @State private var result: String?
    @State private var problem: String?

    private static let types: [UTType] = [
        UTType(filenameExtension: AccountFile.fileExtension), UTType(filenameExtension: AccountFile.fileExtension, conformingTo: .data),
    ].compactMap { $0 } + [.json, .data]

    var body: some View {
        List {
            Section {
                Label {
                    Text("This file is your Apple ID").fontWeight(.semibold)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Aurora.danger)
                }
                Text("It holds your Apple ID emails, saved passwords and signing keys, locked with the password you choose here. Anyone who gets the file and that password can use your account. Keep it for yourself, and delete it once you've moved.")
                    .font(.footnote)
                    .foregroundStyle(Aurora.secondaryText)
                Toggle(String(localized: "I understand"), isOn: $understood)
            }
            .auroraRow()

            Section {
                SecureField(String(localized: "New password for the file"), text: $password)
                SecureField(String(localized: "Repeat the password"), text: $again)
                Button { make() } label: {
                    HStack {
                        Text("Export Account File")
                        Spacer()
                        if working { ProgressView() }
                    }
                }
                .disabled(!understood || password.count < AccountFile.shortestPassword || password != again || working)
            } header: {
                Text("Export")
            } footer: {
                Text("At least \(AccountFile.shortestPassword) characters, and not your Apple ID password. It can't be recovered.")
            }
            .auroraRow()

            Section {
                Button(String(localized: "Import Account File")) { importing = true }.disabled(working)
            } header: {
                Text("Import")
            } footer: {
                Text("Adds its Apple IDs to the ones you have. Apple may still ask for a code the first time.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Account File"))
        .navigationBarTitleDisplayMode(.inline)
        .shareSheet($shared)
        .filePicker(isPresented: $importing, types: Self.types, extensions: [AccountFile.fileExtension]) { picking in
            openPassword = ""
            picked = try? picking.get()
        }
        .alert(String(localized: "Password of the file"), isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }), presenting: picked) { file in
            SecureField(String(localized: "Password"), text: $openPassword)
            Button(String(localized: "Import")) { take(file, openPassword) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .alert(result ?? "", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) { Button("OK", role: .cancel) {} }
        .problemAlert($problem)
        .onDisappear { password = ""; again = "" }
    }

    private func make() {
        working = true
        Task {
            do { shared = SharedFiles(urls: [try await AccountFile.make(password: password)]) } catch { problem = error.localizedDescription }
            password = ""
            again = ""
            working = false
        }
    }

    private func take(_ file: URL, _ password: String) {
        working = true
        Task {
            do {
                let accounts = try await AccountFile.open(file, password: password)
                AccountFile.add(accounts)
                result = String(localized: "Added: \(accounts.map(\.email).joined(separator: ", "))")
            } catch {
                problem = error.localizedDescription
            }
            openPassword = ""
            working = false
        }
    }
}
