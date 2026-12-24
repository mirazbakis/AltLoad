import SwiftUI

/// Tools › Developer Portal: everything Apple keeps for the Apple ID that signs apps, in one
/// place. The menu is there at once, with the numbers from last time until Apple answers.
struct DeveloperPortalView: View {
    @ObservedObject private var controller = CertificatesController.shared
    @ObservedObject private var teams = TeamSettings.shared
    @State private var showSignIn = false
    @State private var signingOut = false

    private var overview: AccountOverview? { controller.shown }
    private var hasAccount: Bool { overview != nil || controller.phase != .signedOut }

    var body: some View {
        AuroraScreen {
            if hasAccount { account } else { welcome }
            status
            if let overview { attention(overview) }
            grid
            more
        }
        .navigationTitle(String(localized: "Developer Portal"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            Button { reload() } label: { Label(String(localized: "Refresh"), systemImage: "arrow.clockwise") }
                .disabled(controller.isBusy)
        }
        .portalSignIn(isPresented: $showSignIn)
        .confirmationDialog(String(localized: "Sign out"), isPresented: $signingOut, titleVisibility: .visible) {
            Button(String(localized: "Sign out"), role: .destructive) { controller.signOut() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .task { if controller.overview == nil, controller.phase == .signedOut, controller.savedCredentials != nil { reload() } }
        .animation(.spring(duration: 0.4), value: controller.phase)
    }

    // MARK: - Account

    private var account: some View {
        GlassCard {
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Aurora.frost, Aurora.accentDeep)
                VStack(alignment: .leading, spacing: 3) {
                    Text(overview?.team.displayName ?? controller.appleID)
                        .font(.headline)
                        .foregroundStyle(Aurora.frost)
                        .lineLimit(1)
                    if let team = overview?.team {
                        Text(controller.appleID).font(.footnote).foregroundStyle(Aurora.secondaryText).lineLimit(1).truncationMode(.middle)
                        Text(kind(team).kindTitle).font(.caption).foregroundStyle(Aurora.mist).lineLimit(1)
                        Text(verbatim: team.id).font(.caption.monospaced()).foregroundStyle(Aurora.secondaryText).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 4)
                Menu {
                    if let list = overview?.teams, list.count > 1 {
                        Picker(String(localized: "Developer Team"), selection: team) {
                            ForEach(list) { Text($0.displayName).tag($0.id) }
                        }
                    }
                    if let id = overview?.team.id {
                        Button(String(localized: "Copy Team ID"), systemImage: "doc.on.doc") { UIPasteboard.general.string = id }
                    }
                    Button(String(localized: "Use Another Apple ID"), systemImage: "person.crop.circle.badge.plus") { showSignIn = true }
                    Button(String(localized: "Sign out"), systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { signingOut = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Aurora.sky)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .disabled(controller.isBusy)
                .accessibilityLabel(String(localized: "Account"))
            }
        }
    }

    /// The team in the overview has no type; the list of teams does.
    private func kind(_ team: DevTeam) -> DevTeam { overview?.teams?.first { $0.id == team.id } ?? team }

    private var team: Binding<String> {
        Binding(get: { overview?.team.id ?? "" }, set: {
            teams.select($0, for: controller.appleID)
            reload()
        })
    }

    private var welcome: some View {
        VStack(spacing: 14) {
            GlassCard {
                Text("Sign in to see and manage what Apple keeps for your Apple ID.")
                    .font(.subheadline)
                    .foregroundStyle(Aurora.secondaryText)
            }
            GlassActionButton(title: "Sign In", systemImage: "person.crop.circle", prominent: true) { reload() }
                .disabled(controller.isBusy)
        }
    }

    // MARK: - State

    @ViewBuilder
    private var status: some View {
        switch controller.phase {
        case .loading(let stage):
            HStack(spacing: 10) {
                ProgressView()
                Text(stage).font(.footnote).foregroundStyle(Aurora.secondaryText)
            }
            .frame(maxWidth: .infinity)
        case .failed(let message):
            GlassCard(tint: Aurora.danger) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(String(localized: "Couldn't load"), systemImage: "xmark.octagon.fill").font(.headline).foregroundStyle(Aurora.danger)
                    Text(message).font(.footnote).foregroundStyle(Aurora.secondaryText).lineLimit(8).textSelection(.enabled)
                    if let help = ErrorHelp.matching(message) { ErrorHelpRow(help: help) }
                    Button(String(localized: "Try Again")) { reload() }.buttonStyle(AltLoadButtonStyle(prominent: false))
                }
            }
        default:
            if let date = controller.shownDate {
                Text("Updated \(date.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(Aurora.secondaryText)
            }
        }
    }

    /// Only what needs someone to act or wait.
    @ViewBuilder
    private func attention(_ overview: AccountOverview) -> some View {
        if overview.appIDsLeft(since: controller.shownDate ?? .now) == 0 {
            notice("clock.fill", String(localized: "No App IDs left"),
                   overview.nextFreeAppID.map { String(localized: "Next one frees up \($0.formatted(.relative(presentation: .named))).") })
        }
        if let certificate = overview.certificates.first(where: { $0.isAltLoad && ($0.expiration ?? .distantFuture) < .now.addingTimeInterval(14 * 24 * 60 * 60) }),
           let expiration = certificate.expiration {
            notice("exclamationmark.triangle.fill", String(localized: "AltLoad's certificate expires soon"),
                   expiration.formatted(date: .abbreviated, time: .omitted))
        }
    }

    private func notice(_ symbol: String, _ title: String, _ detail: String?) -> some View {
        GlassCard(tint: Aurora.ember) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).foregroundStyle(Aurora.ember)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Aurora.secondaryText) }
                }
            }
        }
    }

    // MARK: - Menu

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
            let certificates = overview?.certificates.count
            tile("Certificates", "signature", certificates, of: overview?.certificateLimit) { CertificatesView().environment(\.inPortal, true) }
            tile("App IDs", "tag.fill", appIDsUsed, of: overview?.appIds.max) { AppIDsView().environment(\.inPortal, true) }
            tile("Devices", "iphone.gen3", overview?.devices.count) { PortalDevicesView() }
            tile("App Groups", "square.on.square.dashed", overview?.appGroups?.count) { AppGroupsView() }
        }
    }

    private var appIDsUsed: Int? {
        guard let overview else { return nil }
        if let max = overview.appIds.max, let left = overview.appIDsLeft(since: controller.shownDate ?? .now) { return max - left }
        return overview.appIds.items?.count
    }

    private func tile(_ title: LocalizedStringKey, _ symbol: String, _ count: Int?, of limit: Int? = nil, @ViewBuilder page: () -> some View) -> some View {
        NavigationLink(destination: page()) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    IconTile(symbol: symbol, tint: Aurora.accentDeep, size: 34)
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Aurora.secondaryText)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: count.map { $0.formatted() } ?? "–")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(count == nil ? Aurora.secondaryText : Aurora.frost)
                        .contentTransition(.numericText())
                    if count != nil, let limit, limit > 0 {
                        Text(verbatim: "/ \(limit.formatted())").font(.subheadline.weight(.medium)).foregroundStyle(Aurora.secondaryText)
                    }
                }
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost).lineLimit(1).minimumScaleFactor(0.8)
                // Kept clear without a limit, so the tiles stay the same height.
                GlassProgressBar(value: limit.map { Double(count ?? 0) / Double(max($0, 1)) } ?? 0, height: 4)
                    .opacity(count != nil && (limit ?? 0) > 0 ? 1 : 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var more: some View {
        VStack(spacing: 0) {
            row("Profiles on This iPhone", "doc.text.fill") { DeviceProfilesView() }
            Divider().overlay(Aurora.hairline).padding(.leading, 54)
            row("Export Certificate and Profile", "square.and.arrow.up.fill") { SigningExportView() }
            Divider().overlay(Aurora.hairline).padding(.leading, 54)
            row("Entitlements", "checklist") { EntitlementsView() }
        }
        .cardSurface()
    }

    private func row(_ title: LocalizedStringKey, _ symbol: String, @ViewBuilder page: () -> some View) -> some View {
        NavigationLink(destination: page()) {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(Aurora.accent).frame(width: 26)
                Text(title).foregroundStyle(Aurora.frost).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Aurora.secondaryText)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func reload() {
        if !controller.reload() { showSignIn = true }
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
    @State private var showSignIn = false

    var body: some View {
        switch controller.phase {
        case .signedOut:
            Section {
                Button(String(localized: "Sign In")) { if !controller.reload() { showSignIn = true } }
                    .fullScreenCover(isPresented: $showSignIn) {
                        SignInSheet(anisetteURL: InstallController.shared.anisetteURL) { credentials, remember in
                            controller.load(with: credentials, remember: remember)
                        }
                        .auroraTheme()
                    }
            } footer: {
                Text("Sign in to see and manage what Apple keeps for your Apple ID.")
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
                ForEach(controller.shown?.devices ?? []) { device in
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
                let groups = controller.shown?.appGroups ?? []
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
                    ForEach(controller.shown?.appIds.items ?? []) { Text($0.name.isEmpty ? $0.identifier : $0.name).tag($0.id) }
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
        let chosen = controller.shown?.appIds.items?.first { $0.id == appID }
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
