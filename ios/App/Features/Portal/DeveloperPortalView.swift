import SwiftUI

/// Tools › Developer Portal: everything Apple keeps for the Apple ID that signs apps, in one
/// place. Certificates, App IDs, devices, app groups, profiles, and exporting them.
struct DeveloperPortalView: View {
    @ObservedObject private var controller = CertificatesController.shared
    @State private var showSignIn = false

    var body: some View {
        List {
            switch controller.phase {
            case .failed(let message):
                Section {
                    Label(String(localized: "Couldn't load"), systemImage: "xmark.octagon.fill").foregroundStyle(Aurora.danger)
                    Text(message).font(.footnote).foregroundStyle(Aurora.secondaryText).textSelection(.enabled)
                    Button(String(localized: "Try Again")) { reload() }
                }
                .auroraRow()
            case .loading(let stage):
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(stage).foregroundStyle(Aurora.secondaryText)
                    }
                }
                .auroraRow()
            default:
                EmptyView()
            }

            if let overview = controller.overview {
                loaded(overview)
            } else if controller.phase == .signedOut {
                Section {
                    Button(String(localized: "Sign In")) { reload() }
                } footer: {
                    Text("Sign in to see and manage what Apple keeps for your Apple ID.")
                }
                .auroraRow()
            }

            Section {
                NavigationLink { DeviceProfilesView() } label: { label("Profiles on This iPhone", "doc.text.fill", nil) }
            } footer: {
                Text("These work without signing in.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Developer Portal"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { reload() } label: { Label(String(localized: "Refresh"), systemImage: "arrow.clockwise") }
                .disabled(controller.isBusy)
        }
        .portalSignIn(isPresented: $showSignIn)
        .task { if controller.overview == nil, controller.phase == .signedOut, controller.savedCredentials != nil { reload() } }
    }

    @ViewBuilder
    private func loaded(_ overview: AccountOverview) -> some View {
        Section {
            LabeledContent(String(localized: "Apple ID"), value: controller.appleID)
            LabeledContent(String(localized: "Developer Team"), value: overview.team.displayName)
            LabeledContent(String(localized: "Team ID"), value: overview.team.id)
        }
        .auroraRow()

        Section {
            NavigationLink { CertificatesView().environment(\.inPortal, true) } label: {
                label("Certificates", "signature", overview.certificateLimit.map { "\(overview.certificates.count)/\($0)" } ?? "\(overview.certificates.count)")
            }
            NavigationLink { AppIDsView().environment(\.inPortal, true) } label: { label("App IDs", "tag.fill", "\(overview.appIds.items?.count ?? 0)") }
            NavigationLink { PortalDevicesView() } label: { label("Devices", "iphone.gen3", "\(overview.devices.count)") }
            NavigationLink { AppGroupsView() } label: { label("App Groups", "square.on.square.dashed", "\(overview.appGroups?.count ?? 0)") }
        }
        .auroraRow()

        Section {
            NavigationLink { SigningExportView() } label: { label("Export Certificate and Profile", "square.and.arrow.up.on.square.fill", nil) }
        }
        .auroraRow()
    }

    private func label(_ title: LocalizedStringKey, _ symbol: String, _ value: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Aurora.accent).frame(width: 26)
            Text(title)
            Spacer(minLength: 8)
            if let value { Text(value).foregroundStyle(Aurora.secondaryText).monospacedDigit() }
        }
    }

    private func reload() {
        guard !controller.isBusy else { return }
        if controller.overview != nil {
            controller.refresh()
        } else if let saved = controller.savedCredentials {
            controller.load(with: saved)
        } else {
            showSignIn = true
        }
    }
}

private struct InPortalKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The portal asks for Apple's code itself, so its pages don't.
    var inPortal: Bool {
        get { self[InPortalKey.self] }
        set { self[InPortalKey.self] = newValue }
    }
}

extension View {
    /// The sign-in sheet and the code question, which every page of the portal can bring up.
    func portalSignIn(isPresented: Binding<Bool>) -> some View { modifier(PortalSignIn(isPresented: isPresented)) }
}

private struct PortalSignIn: ViewModifier {
    @Binding var isPresented: Bool
    @ObservedObject private var controller = CertificatesController.shared

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $isPresented) {
                SignInSheet(anisetteURL: InstallController.shared.anisetteURL) { credentials, remember in
                    controller.load(with: credentials, remember: remember)
                }
                .auroraTheme()
            }
            .fullScreenCover(item: $controller.twoFactor) { prompt in
                TwoFactorSheet(prompt: prompt) { controller.respond($0) }.auroraTheme()
            }
    }
}

/// What the last request answered, at the top of a page of the portal.
struct PortalStatus: View {
    @ObservedObject private var controller = CertificatesController.shared

    var body: some View {
        switch controller.phase {
        case .loading(let stage):
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(stage).foregroundStyle(Aurora.secondaryText)
                }
            }
            .auroraRow()
        case .failed(let message):
            Section {
                Text(message).font(.footnote).foregroundStyle(Aurora.danger).textSelection(.enabled)
            }
            .auroraRow()
        default:
            EmptyView()
        }
    }
}

/// The team's devices, and registering another one.
struct PortalDevicesView: View {
    @ObservedObject private var controller = CertificatesController.shared
    @State private var adding = false
    @State private var name = ""
    @State private var udid = ""

    var body: some View {
        List {
            PortalStatus()
            Section {
                ForEach(controller.overview?.devices ?? []) { device in
                    TwoLineRow(title: device.name.isEmpty ? String(localized: "Unknown device") : device.name, detail: device.udid, mono: true)
                        .contextMenu {
                            Button(String(localized: "Copy UDID"), systemImage: "doc.on.doc") { UIPasteboard.general.string = device.udid }
                        }
                }
            } footer: {
                Text("Apps signed with this team only open on these devices. Apple doesn't let anyone remove one before the team's year is over.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Devices"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { name = ""; udid = ""; adding = true } label: { Label(String(localized: "Add"), systemImage: "plus") }
                .disabled(controller.isBusy)
        }
        .alert(String(localized: "Register a device"), isPresented: $adding) {
            TextField(String(localized: "Name"), text: $name)
            TextField("UDID", text: $udid).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button(String(localized: "Add")) {
                controller.change(["op": "add_device", "name": name.isEmpty ? "iPhone" : name, "udid": udid.trimmingCharacters(in: .whitespaces)])
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("It takes up one of the team's places for the year.")
        }
    }
}

struct AppGroupsView: View {
    @ObservedObject private var controller = CertificatesController.shared
    @State private var adding = false
    @State private var name = ""
    @State private var identifier = ""
    @State private var deleting: DevAppGroup?

    var body: some View {
        List {
            PortalStatus()
            Section {
                let groups = controller.overview?.appGroups ?? []
                if groups.isEmpty { Text("No app groups yet.").foregroundStyle(Aurora.secondaryText) }
                ForEach(groups) { group in
                    TwoLineRow(title: group.name.isEmpty ? group.identifier : group.name, detail: group.identifier, mono: true)
                        .swipeActions {
                            Button(String(localized: "Delete"), role: .destructive) { deleting = group }.disabled(controller.isBusy)
                        }
                        .contextMenu {
                            Button(String(localized: "Copy Identifier"), systemImage: "doc.on.doc") { UIPasteboard.general.string = group.identifier }
                        }
                }
            } footer: {
                Text("Apps and their extensions share data through these. AltLoad makes them when an app needs one.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "App Groups"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { name = ""; identifier = ""; adding = true } label: { Label(String(localized: "Add"), systemImage: "plus") }
                .disabled(controller.isBusy)
        }
        .alert(String(localized: "Add an app group"), isPresented: $adding) {
            TextField(String(localized: "Name"), text: $name)
            TextField("group.com.example.app", text: $identifier).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(String(localized: "Add")) {
                let id = identifier.trimmingCharacters(in: .whitespaces)
                controller.change(["op": "add_app_group", "name": name.isEmpty ? "AltLoad" : name, "identifier": id])
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .alert(String(localized: "Delete \(deleting?.identifier ?? "")?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { group in
            Button(String(localized: "Delete"), role: .destructive) { controller.change(["op": "delete_app_group", "groupId": group.id]) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { _ in
            Text("Apps that use it can't be refreshed until they're signed and installed again.")
        }
    }
}

/// The certificate with its private key and an app's provisioning profile, for other signers.
struct SigningExportView: View {
    @ObservedObject private var controller = CertificatesController.shared
    @State private var appID: String = ""
    @State private var password = ""
    @State private var again = ""
    @State private var understood = false
    @State private var shared: SharedFiles?

    var body: some View {
        List {
            Section {
                Label {
                    Text("Keep these files to yourself").fontWeight(.semibold)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Aurora.danger)
                }
                Text("The .p12 holds your private key. Anyone who has it and its password can sign apps as you, and Apple may then revoke the certificate or lock the account. Never send it to someone or upload it to a signing website.")
                    .font(.footnote)
                    .foregroundStyle(Aurora.secondaryText)
                Toggle(String(localized: "I understand"), isOn: $understood)
            }
            .auroraRow()

            PortalStatus()

            Section {
                SecureField(String(localized: "Password for the .p12"), text: $password)
                SecureField(String(localized: "Repeat the password"), text: $again)
                if !again.isEmpty, again != password {
                    Text("The passwords aren't the same.").font(.footnote).foregroundStyle(Aurora.danger)
                }
            }
            .auroraRow()

            Section {
                Picker(String(localized: "Profile of"), selection: $appID) {
                    Text("No profile").tag("")
                    ForEach(controller.overview?.appIds.items ?? []) { Text($0.name.isEmpty ? $0.identifier : $0.name).tag($0.id) }
                }
            } footer: {
                Text("A provisioning profile belongs to one App ID and only works for apps with that bundle ID. With a free Apple ID it lasts 7 days.")
            }
            .auroraRow()

            Section {
                Button(String(localized: "Export")) { export() }
                    .disabled(!understood || password.isEmpty || password != again || controller.isBusy)
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Export"))
        .navigationBarTitleDisplayMode(.inline)
        .shareSheet($shared)
    }

    private func export() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("signing-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let p12 = folder.appendingPathComponent("AltLoad.p12")
        let chosen = controller.overview?.appIds.items?.first { $0.id == appID }
        var request: [String: Any] = ["op": "export", "path": p12.path, "exportPassword": password]
        var files = [p12]
        if let chosen {
            let name = (chosen.name.isEmpty ? chosen.identifier : chosen.name).components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
            let profile = folder.appendingPathComponent("\(name).mobileprovision")
            request["appIdId"] = chosen.id
            request["profilePath"] = profile.path
            files.append(profile)
        }
        controller.change(request) {
            password = ""
            again = ""
            shared = SharedFiles(urls: files)
        }
    }
}
