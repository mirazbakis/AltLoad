import SwiftUI

// MARK: - Apple ID

/// Full-screen Apple ID sign-in (used by Tools › Certificates; installs sign in inside InstallFlowView).
struct SignInSheet: View {
    let anisetteURL: String
    let onContinue: (AppleIDCredentials, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var email: String
    @State private var password = ""
    @State private var remember = true

    /// `email` starts the form with that Apple ID; empty to add another one.
    init(anisetteURL: String, email: String = AppleIDStore.email, onContinue: @escaping (AppleIDCredentials, Bool) -> Void) {
        self.anisetteURL = anisetteURL
        self.onContinue = onContinue
        _email = State(initialValue: email)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(String(localized: "Apple ID email"), text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(String(localized: "Password"), text: $password)
                        .textContentType(.password)
                } footer: {
                    Text("Your password goes only to Apple. Apple also requires device-identity headers (\"anisette\"), which AltLoad gets from \(host). You can use a secondary Apple ID if you prefer.")
                }
                .auroraRow()

                Section {
                    Toggle(String(localized: "Remember password"), isOn: $remember)
                } footer: {
                    Text("Kept in this iPhone's Keychain so refreshing is one tap. It never syncs to iCloud.")
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Apple ID"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Continue")) {
                        onContinue(AppleIDCredentials(email: email.trimmingCharacters(in: .whitespaces), password: password), remember)
                        dismiss()
                    }
                    .disabled(email.isEmpty || password.isEmpty)
                }
            }
            .onAppear {
                if password.isEmpty, !email.isEmpty, let saved = AppleIDStore.password(for: email) {
                    password = saved
                }
            }
        }
    }

    private var host: String {
        if anisetteURL == AnisetteServers.automatic { return String(localized: "a public server that's working right now") }
        return URL(string: anisetteURL)?.host() ?? anisetteURL
    }
}

// MARK: - Two-factor

struct TwoFactorSheet: View {
    let prompt: TwoFactorPrompt
    let respond: (String) -> Void
    @State private var code = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("000000", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .onChange(of: code) { _, value in
                            code = String(value.filter(\.isNumber).prefix(6))
                        }
                } header: {
                    Text(headline)
                } footer: {
                    if let error = prompt.lastError, !error.isEmpty {
                        Text(error).foregroundStyle(Aurora.danger)
                    }
                }
                .auroraRow()

                Section(String(localized: "Other options")) {
                    Button(String(localized: "Send code to my Apple devices")) { respond("devices") }
                    ForEach(prompt.numbers.filter { $0.id != prompt.selectedNumberID || !prompt.sms }) { number in
                        Button("Text \(number.number)") { respond("sms:\(number.id)") }
                    }
                    ForEach(prompt.numbers) { number in
                        Button("Call \(number.number)") { respond("call:\(number.id)") }
                    }
                    if !prompt.unknown {
                        Button(String(localized: "Resend code")) { respond("resend") }
                    }
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Verification"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel"), role: .cancel) { respond("abort") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Verify") { respond("code:\(code)") }
                        .disabled(code.count != 6)
                }
            }
        }
    }

    private var headline: String {
        if prompt.unknown { return String(localized: "Choose where to get your code") }
        if prompt.sms,
           let id = prompt.selectedNumberID,
           let number = prompt.numbers.first(where: { $0.id == id }) {
            return String(localized: "Enter the code sent to \(number.number)")
        }
        return String(localized: "Enter the code shown on your other Apple devices")
    }
}

// MARK: - Certificate limit

struct RevokeSheet: View {
    let prompt: RevokePrompt
    let respond: (String) -> Void
    @State private var selected: Set<String> = []
    @State private var importing = false
    @State private var passwordFile: URL?
    @State private var password = ""

    /// Another app's certificate is in: stop this run, which would revoke, and sign
    /// again with that one.
    private func useImported(_ result: CertificateHandoff.ImportResult) {
        guard result == .done else { return }
        respond("abort")
        InstallController.shared.retryAfterCertificateWhenIdle()
    }

    var body: some View {
        NavigationStack {
            List {
                if CertificateHandoff.shared.canAskSideStore {
                    Section {
                        Button {
                            respond("abort")
                            CertificateHandoff.shared.askSideStore(for: InstallController.shared.currentAppleID)
                        } label: {
                            Label(String(localized: "Use SideStore's Certificate"), systemImage: "arrow.triangle.2.circlepath")
                        }
                    } footer: {
                        Text("SideStore asks before it shares its certificate. AltLoad then signs with it, and nothing is revoked.")
                    }
                    .auroraRow()
                }
                Section {
                    Button { importing = true } label: {
                        Label(String(localized: "Use a Certificate I Have"), systemImage: "square.and.arrow.down")
                    }
                } footer: {
                    Text("Made with another sideloading app or a computer tool? Import its .p12 or private key and AltLoad signs with it. Nothing is revoked.")
                }
                .auroraRow()
                Section {
                    ForEach(prompt.certificates) { cert in
                        Button {
                            if selected.contains(cert.serial) {
                                selected.remove(cert.serial)
                            } else {
                                selected.insert(cert.serial)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cert.machine.isEmpty ? "Unknown machine" : cert.machine)
                                        .font(.headline)
                                    Text(cert.name.isEmpty ? cert.serial : cert.name)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if cert.xcode == true {
                                        Text("Probably the one Xcode signs with on your Mac.")
                                            .font(.caption)
                                            .foregroundStyle(Aurora.danger)
                                    }
                                }
                                Spacer()
                                Image(systemName: selected.contains(cert.serial) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Aurora.accent)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } footer: {
                    Text("Your Apple ID has reached its limit of development certificates. Choose one to revoke. Apps signed with it by another computer or tool will stop opening until they're signed again.")
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Certificate Limit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel"), role: .cancel) { respond("abort") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Revoke"), role: .destructive) {
                        let data = (try? JSONEncoder().encode(Array(selected))) ?? Data("[]".utf8)
                        respond(String(data: data, encoding: .utf8) ?? "[]")
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .filePicker(isPresented: $importing, types: CertificatesView.certificateTypes, extensions: ["p12", "pfx", "pem", "key"]) { result in
                guard let url = try? result.get() else { return }
                let appleID = InstallController.shared.currentAppleID
                let outcome = CertificateHandoff.shared.importFile(url, password: nil, for: appleID)
                if outcome == .needsPassword {
                    password = ""
                    passwordFile = url
                } else {
                    useImported(outcome)
                }
            }
            .alert(String(localized: "Password of the .p12"), isPresented: Binding(get: { passwordFile != nil }, set: { if !$0 { passwordFile = nil } })) {
                SecureField(String(localized: "Password"), text: $password)
                Button(String(localized: "Import")) {
                    if let file = passwordFile {
                        useImported(CertificateHandoff.shared.importFile(file, password: password, for: InstallController.shared.currentAppleID))
                    }
                    passwordFile = nil
                }
                Button(String(localized: "Cancel"), role: .cancel) { passwordFile = nil }
            }
        }
    }
}
