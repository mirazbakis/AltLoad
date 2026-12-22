import SwiftUI
import UniformTypeIdentifiers

/// Certificate manager for the signed-in Apple ID's own free development
/// certificates: view their details and revoke them. Also shows the App IDs
/// and registered devices on the team, and a small Tools section.
struct CertificatesView: View {
    @StateObject private var controller = CertificatesController.shared
    @ObservedObject private var teams = TeamSettings.shared
    @State private var showSignIn = false
    @Environment(\.inPortal) private var inPortal
    @State private var pendingRevoke: DevCertificate?
    @State private var askExportPassword = false
    @State private var exportPassword = ""
    @ObservedObject private var handoff = CertificateHandoff.shared
    @State private var importing = false
    @State private var importFile: URL?
    @State private var importPassword = ""

    // Certificates for signing custom apps (picked from the AltLoad Installs or imported).
    @ObservedObject private var certStore = CertStore.shared
    @State private var showCertPicker = false
    @State private var pickP12 = false
    @State private var pickProfile = false
    @State private var pendingP12: URL?
    @State private var pendingProfile: URL?
    @State private var newCertPassword = ""
    @State private var newCertName = ""
    @State private var askNewCert = false
    @State private var certError: String?

    /// .p12 types, as for the Apple ID handoff importer.
    private static let p12Types: [UTType] = [
        .pkcs12, UTType(filenameExtension: "p12"), UTType(filenameExtension: "p12", conformingTo: .data),
        UTType(filenameExtension: "pfx", conformingTo: .data),
    ].compactMap { $0 } + [.zip, .data]
    private static let profileTypes: [UTType] = [
        UTType(filenameExtension: "mobileprovision", conformingTo: .data),
        UTType(filenameExtension: "provisionprofile", conformingTo: .data),
    ].compactMap { $0 } + [.data]

    var body: some View {
        AuroraScreen {
            header

            switch controller.phase {
            case .signedOut:
                signedOut
            case .loading(let stage):
                loading(stage)
            case .loaded:
                if let overview = controller.overview {
                    content(overview)
                    exportCard
                    importCard
                }
            case .failed(let message):
                failure(message)
            }

            pickedCertificatesSection
        }
        .navigationTitle(String(localized: "Certificates"))
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    controller.refresh()
                } label: {
                    Label(String(localized: "Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(controller.isBusy || controller.overview == nil)
            }
        }
        .fullScreenCover(isPresented: $showSignIn) {
            SignInSheet(anisetteURL: InstallController.shared.anisetteURL) { credentials, remember in
                controller.load(with: credentials, remember: remember)
            }
            .auroraTheme()
        }
        .fullScreenCover(item: inPortal ? .constant(nil) : $controller.twoFactor) { prompt in
            TwoFactorSheet(prompt: prompt) { controller.respond($0) }
                .auroraTheme()
        }
        .confirmationDialog(
            String(localized: "Revoke this certificate?"),
            isPresented: Binding(get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } }),
            presenting: pendingRevoke
        ) { cert in
            Button(String(localized: "Revoke \(cert.displayName)"), role: .destructive) {
                controller.revoke([cert])
                pendingRevoke = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { pendingRevoke = nil }
        } message: { _ in
            Text("Apps signed with this certificate will stop opening until they're signed again. This can't be undone.")
        }
        .animation(.spring(duration: 0.5, bounce: 0.2), value: controller.phase)
        .alert(String(localized: "Developer team"), isPresented: Binding(
            get: { teams.fallbackNote != nil },
            set: { if !$0 { teams.fallbackNote = nil } }
        )) {
            Button("OK", role: .cancel) { teams.fallbackNote = nil }
        } message: {
            Text(teams.fallbackNote ?? "")
        }
        .sheet(isPresented: $showCertPicker) {
            CertPickerSheet { _ in }.auroraTheme()
        }
        .filePicker(isPresented: $pickP12, types: Self.p12Types, extensions: ["p12", "pfx", "zip"]) { result in
            guard let url = try? result.get() else { return }
            if url.pathExtension.lowercased() == "zip" {
                do {
                    let found = try CertificateArchive.open(url)
                    pendingP12 = found.p12
                    pendingProfile = found.profile
                    newCertPassword = found.password ?? ""
                    newCertName = url.deletingPathExtension().lastPathComponent
                    askNewCert = true
                } catch {
                    certError = error.localizedDescription
                }
                return
            }
            pendingP12 = url
            // Then ask for the matching provisioning profile.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { pickProfile = true }
        }
        .filePicker(isPresented: $pickProfile, types: Self.profileTypes, extensions: ["mobileprovision", "provisionprofile"]) { result in
            guard let url = try? result.get() else { pendingP12 = nil; return }
            pendingProfile = url
            newCertPassword = ""
            newCertName = ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { askNewCert = true }
        }
        .alert(String(localized: "Name this certificate"), isPresented: $askNewCert) {
            TextField(String(localized: "Name (optional)"), text: $newCertName)
            SecureField(String(localized: "Password (default 1)"), text: $newCertPassword)
            Button(String(localized: "Add")) { addImportedCertificate() }
            Button(String(localized: "Cancel"), role: .cancel) { pendingP12 = nil; pendingProfile = nil }
        } message: {
            Text("Enter the certificate's password if it has one, and a name to tell it apart from others.")
        }
        .alert(String(localized: "Couldn't add the certificate"), isPresented: Binding(get: { certError != nil }, set: { if !$0 { certError = nil } })) {
            Button("OK", role: .cancel) { certError = nil }
        } message: {
            Text(certError ?? "")
        }
    }

    // MARK: - Certificates for custom apps

    private var pickedCertificatesSection: some View {
        VStack(spacing: 10) {
            SectionLabel(title: "Certificates for custom apps", trailing: certStore.certs.isEmpty ? nil : "\(certStore.certs.count)")
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Sign a custom IPA with a certificate instead of your Apple ID. Pick one from the AltLoad Installs, or import your own. Choose it on the install screen under “Sign with”.")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        showCertPicker = true
                    } label: {
                        Label(String(localized: "Pick a certificate from the AltLoad Installs"), systemImage: "square.and.arrow.down.on.square")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AltLoadButtonStyle())
                    Button {
                        pendingP12 = nil
                        pendingProfile = nil
                        pickP12 = true
                    } label: {
                        Label(String(localized: "Import Certificate…"), systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AltLoadButtonStyle(prominent: false))
                }
            }
            ForEach(certStore.certs) { cert in
                pickedCertificateCard(cert)
            }
        }
    }

    private func pickedCertificateCard(_ cert: PickedCertificate) -> some View {
        GlassCard {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(Aurora.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cert.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text(cert.fromInstalls ? String(localized: "From the AltLoad Installs") : String(localized: "Imported"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(role: .destructive) {
                    certStore.remove(cert)
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(Aurora.danger)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func addImportedCertificate() {
        guard let p12 = pendingP12, let profile = pendingProfile else { return }
        do {
            _ = try certStore.importPair(p12URL: p12, profileURL: profile, password: newCertPassword, name: newCertName)
        } catch {
            certError = error.localizedDescription
        }
        pendingP12 = nil
        pendingProfile = nil
    }

    // MARK: - Export

    /// AltLoad's certificate as a .p12, for other signers on this Apple ID.
    private var exportCard: some View {
        VStack(spacing: 10) {
            SectionLabel(title: "Export")
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Save AltLoad's certificate and its private key as a .p12. Anyone who has the file and its password can sign apps as you, so keep both to yourself.")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if let file = controller.exported {
                        ShareLink(item: file) {
                            Label(String(localized: "Share .p12"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AltLoadButtonStyle())
                    } else {
                        Button {
                            exportPassword = ""
                            askExportPassword = true
                        } label: {
                            Label(String(localized: "Export Certificate…"), systemImage: "key.fill").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AltLoadButtonStyle(prominent: false))
                        .disabled(controller.isBusy)
                    }
                }
            }
        }
        .alert(String(localized: "Password for the .p12"), isPresented: $askExportPassword) {
            SecureField(String(localized: "Password"), text: $exportPassword)
            Button(String(localized: "Export")) { controller.export(password: exportPassword) }
                .disabled(exportPassword.isEmpty)
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    // MARK: - Another app's certificate

    /// .p12 and bare keys (.pem, .key, or a key file with no extension), so the data fallback stays.
    static let certificateTypes: [UTType] = [
        .pkcs12, UTType(filenameExtension: "p12"), UTType(filenameExtension: "p12", conformingTo: .data),
        UTType(filenameExtension: "pfx", conformingTo: .data), UTType(filenameExtension: "pem", conformingTo: .data),
        UTType(filenameExtension: "key", conformingTo: .data), .x509Certificate, .plainText,
    ].compactMap { $0 } + [.data]

    /// Signs with a certificate SideStore or another app made, so it needn't be revoked.
    private var importCard: some View {
        VStack(spacing: 10) {
            SectionLabel(title: "Another App's Certificate")
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Sign with a certificate another app already made on this Apple ID instead of revoking it. SideStore can hand its certificate over. From AltStore, a computer tool or any other sideloading app, import the .p12, or just its private key (.pem or a key file).")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if handoff.canAskSideStore {
                        Button {
                            handoff.askSideStore(for: controller.appleID)
                        } label: {
                            Label(String(localized: "Use SideStore's Certificate"), systemImage: "arrow.triangle.2.circlepath")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AltLoadButtonStyle())
                    }
                    Button { importing = true } label: {
                        Label(String(localized: "Import Certificate or Key"), systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AltLoadButtonStyle(prominent: false))
                }
            }
        }
        .filePicker(isPresented: $importing, types: Self.certificateTypes, extensions: ["p12", "pfx", "pem", "key"]) { result in
            guard let url = try? result.get() else { return }
            // A bare key goes straight in; a .p12 asks for its password first.
            if handoff.importFile(url, password: nil, for: controller.appleID) == .needsPassword {
                importPassword = ""
                importFile = url
            }
        }
        .alert(String(localized: "Password of the .p12"), isPresented: Binding(get: { importFile != nil }, set: { if !$0 { importFile = nil } })) {
            SecureField(String(localized: "Password"), text: $importPassword)
            Button(String(localized: "Import")) {
                if let importFile { handoff.importFile(importFile, password: importPassword, for: controller.appleID) }
                importFile = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) { importFile = nil }
        }
    }

    // MARK: - Team

    /// Which team AltLoad signs with. Automatic is the account's first team.
    private func teamCard(_ overview: AccountOverview) -> some View {
        let list = overview.teams ?? [overview.team]
        let appleID = controller.appleID
        let selection = Binding<String?>(
            get: { teams.teamID(for: appleID) },
            set: { id in
                teams.select(id, for: appleID)
                controller.refresh()
            })
        return VStack(spacing: 10) {
            SectionLabel(title: "Developer Team", trailing: list.count > 1 ? "\(list.count)" : nil)
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Sign with").font(.subheadline.weight(.semibold))
                        Spacer()
                        Picker(String(localized: "Developer Team"), selection: selection) {
                            Text(String(localized: "Automatic (\(list.first?.displayName ?? ""))")).tag(String?.none)
                            ForEach(list) { team in
                                Text("\(team.displayName) · \(team.kindTitle)").tag(String?.some(team.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Aurora.sky)
                        .disabled(controller.isBusy)
                    }
                    detail(String(localized: "Team ID"), overview.team.id, mono: true)
                    detail(String(localized: "Type"), overview.team.kindTitle)
                    Text(list.count > 1
                         ? String(localized: "Installs, refreshes and this screen use the team you pick. Automatic uses the first one.")
                         : String(localized: "This Apple ID has one team, so AltLoad always uses it."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 12) {
            GlassBadge(systemImage: "checkmark.seal", tint: Aurora.accent, size: 84)
            Text("Your certificates")
                .font(.title2.bold())
                .foregroundStyle(Aurora.frost)
            Text("Manage the development certificates on your own Apple ID.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    // MARK: - States

    private var signedOut: some View {
        VStack(spacing: 14) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sign in to see your certificates")
                        .font(.headline)
                    Text("AltLoad reads and revokes the development certificates on your Apple ID — the same ones it uses to sign apps. A free account allows a limited number at once.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            GlassActionButton(title: "Sign In", systemImage: "person.crop.circle", prominent: true) {
                if let saved = controller.savedCredentials {
                    controller.load(with: saved)
                } else {
                    showSignIn = true
                }
            }
        }
    }

    private func loading(_ stage: String) -> some View {
        GlassCard {
            HStack(spacing: 16) {
                ProgressRing(value: nil, lineWidth: 6, size: 44)
                Text(stage)
                    .font(.headline)
                    .contentTransition(.opacity)
            }
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 14) {
            GlassCard(tint: Aurora.danger) {
                VStack(alignment: .leading, spacing: 8) {
                    Label(String(localized: "Couldn't load"), systemImage: "xmark.octagon.fill")
                        .font(.title3.bold())
                        .foregroundStyle(Aurora.danger)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            GlassActionButton(title: "Try Again", systemImage: "arrow.clockwise", prominent: true) {
                if let saved = controller.savedCredentials {
                    controller.load(with: saved)
                } else {
                    showSignIn = true
                }
            }
        }
    }

    // MARK: - Loaded content

    private func content(_ overview: AccountOverview) -> some View {
        VStack(spacing: 22) {
            usageCard(overview)
            teamCard(overview)

            VStack(spacing: 10) {
                SectionLabel(title: "Certificates", trailing: "\(overview.certificates.count)")
                if overview.certificates.isEmpty {
                    GlassCard {
                        Text("No development certificates yet. One is created the first time you install an app.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(overview.certificates) { cert in
                        certificateCard(cert)
                    }
                }
            }

            if let items = overview.appIds.items, !items.isEmpty {
                VStack(spacing: 10) {
                    SectionLabel(title: "App IDs", trailing: appIdTrailing(overview.appIds))
                    GlassCard {
                        VStack(spacing: 12) {
                            ForEach(items.prefix(8)) { appID in
                                appIdRow(appID)
                                if appID.id != items.prefix(8).last?.id { Divider().overlay(Aurora.frost.opacity(0.1)) }
                            }
                            if items.count > 8 {
                                Text("+ \(items.count - 8) more")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }

            if !overview.devices.isEmpty {
                VStack(spacing: 10) {
                    SectionLabel(title: "Devices", trailing: "\(overview.devices.count)")
                    GlassCard {
                        VStack(spacing: 12) {
                            ForEach(overview.devices) { device in
                                deviceRow(device)
                                if device.id != overview.devices.last?.id { Divider().overlay(Aurora.frost.opacity(0.1)) }
                            }
                        }
                    }
                }
            }

            toolsSection(overview)

            if let updated = controller.lastUpdated {
                Text("Updated \(updated.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func usageCard(_ overview: AccountOverview) -> some View {
        GlassCard {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(overview.team.name.isEmpty ? "Your team" : overview.team.name)
                        .font(.headline)
                    Text(usageText(overview))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if let limit = overview.certificateLimit {
                    ProgressRing(value: Double(overview.certificates.count) / Double(max(limit, 1)),
                                 size: 54, showsPercent: false)
                        .overlay {
                            Text("\(overview.certificates.count)/\(limit)")
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(Aurora.frost)
                        }
                }
            }
        }
    }

    private func certificateCard(_ cert: DevCertificate) -> some View {
        GlassCard(tint: cert.isExpired ? Aurora.danger : nil) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(cert.isExpired ? Aurora.danger : Aurora.success)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(cert.displayName)
                            .font(.headline)
                        if !cert.type.isEmpty {
                            Text(cert.type)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if cert.isAltLoad {
                        GlassChip(text: String(localized: "This app"), tint: Aurora.accent)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    if let expiration = cert.expiration {
                        detail(String(localized: "Expires"), expiration.formatted(date: .abbreviated, time: .omitted)
                               + (cert.isExpired ? String(localized: " · expired") : ""))
                    }
                    if !cert.serial.isEmpty { detail(String(localized: "Serial"), cert.serial, mono: true) }
                    if !cert.machineName.isEmpty { detail(String(localized: "Machine"), cert.machineName) }
                }

                Button(role: .destructive) {
                    pendingRevoke = cert
                } label: {
                    Label(String(localized: "Revoke"), systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(AltLoadButtonStyle(prominent: false, tint: Aurora.danger))
                .disabled(controller.isBusy)
            }
        }
    }

    private func toolsSection(_ overview: AccountOverview) -> some View {
        VStack(spacing: 10) {
            SectionLabel(title: "Tools")
            GlassCard {
                VStack(spacing: 14) {
                    let expired = overview.certificates.filter(\.isExpired)
                    toolRow(
                        title: "Revoke all expired",
                        detail: expired.isEmpty ? String(localized: "None to revoke") : expired.count == 1 ? String(localized: "1 expired certificate") : String(localized: "\(expired.count) expired certificates"),
                        systemImage: "trash.slash",
                        tint: Aurora.danger,
                        disabled: expired.isEmpty || controller.isBusy
                    ) {
                        controller.revoke(expired)
                    }
                    Divider().overlay(Aurora.frost.opacity(0.1))
                    toolRow(
                        title: "Free up a slot",
                        detail: String(localized: "Revoke the oldest certificate"),
                        systemImage: "clock.arrow.circlepath",
                        tint: Aurora.accent,
                        disabled: overview.certificates.isEmpty || controller.isBusy
                    ) {
                        if let oldest = overview.certificates.min(by: { ($0.expiration ?? .distantFuture) < ($1.expiration ?? .distantFuture) }) {
                            pendingRevoke = oldest
                        }
                    }
                    Divider().overlay(Aurora.frost.opacity(0.1))
                    toolRow(
                        title: "Sign out",
                        detail: AppleIDStore.email,
                        systemImage: "person.crop.circle.badge.xmark",
                        tint: Aurora.mist,
                        disabled: controller.isBusy
                    ) {
                        controller.signOut()
                    }
                }
            }
        }
    }

    // MARK: - Rows

    private func appIdRow(_ appID: DevAppID) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "app.badge")
                .foregroundStyle(Aurora.mist)
            VStack(alignment: .leading, spacing: 1) {
                Text(appID.name).font(.subheadline.weight(.medium))
                Text(appID.identifier).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }

    private func deviceRow(_ device: DevDevice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "iphone.gen3")
                .foregroundStyle(Aurora.mist)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name.isEmpty ? "Device" : device.name).font(.subheadline.weight(.medium))
                Text(device.udid).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }

    private func toolRow(title: LocalizedStringKey, detail: String, systemImage: String, tint: Color, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(symbol: systemImage, tint: tint, size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    private func detail(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(mono ? .caption.monospaced() : .caption)
                .foregroundStyle(Aurora.frost)
                .textSelection(.enabled)
        }
    }

    private func usageText(_ overview: AccountOverview) -> String {
        var parts: [String] = []
        if let limit = overview.certificateLimit {
            parts.append(String(localized: "\(overview.certificates.count) of \(limit) certificates"))
        } else {
            parts.append(String(localized: "\(overview.certificates.count) certificates"))
        }
        if let available = overview.appIds.available, let max = overview.appIds.max {
            parts.append(String(localized: "\(max - available)/\(max) App IDs"))
        }
        return parts.joined(separator: " · ")
    }

    private func appIdTrailing(_ appIds: AccountOverview.AppIDs) -> String {
        guard let items = appIds.items else { return "" }
        if let max = appIds.max { return String(localized: "\(items.count)/\(max)") }
        return String(localized: "\(items.count)")
    }
}
