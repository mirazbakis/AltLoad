import SwiftUI
@preconcurrency import UserNotifications

/// Settings, opened from the gear at the top right of every tab.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var health = HealthCheck.shared
    @State private var showVPNGuide = false
    @StateObject private var pairing = PairingController.shared
    @StateObject private var install = InstallController.shared
    @StateObject private var anisette = AnisetteServers.shared
    @StateObject private var account = CertificatesController.shared
    @StateObject private var autoRefresh = AutoRefresh.shared
    @State private var anisetteChoice = ""
    @AppStorage(AppOpener.afterInstallKey) private var opensAfter = false
    @AppStorage(InstallReview.enabledKey) private var reviews = true
    @AppStorage(AppIcons.simpleKey) private var simpleIcons = false
    @AppStorage(RefreshMode.defaultsKey) private var refreshMode = RefreshMode.smart.rawValue
    @AppStorage(AppUpdates.enabledKey) private var tellsUpdates = true
    @AppStorage(ExpiryReminder.enabledKey) private var reminds = true
    @AppStorage(ExpiryReminder.daysKey) private var remindsBefore = 1
    private static let customTag = "custom"
    @State private var appleID = AppleIDStore.email
    @State private var accounts = AppleIDStore.accounts
    @State private var addingAccount = false
    @State private var targetIP = LoopbackVPN.targetIP
    @State private var vpnActive = LoopbackVPN.isActive
    @State private var checkingLoopback = false
    @State private var loopback: LoopbackCheck.Result?
    @AppStorage(PauseForVPN.defaultsKey) private var pausesForVPN = false
    @AppStorage(UpdateChecker.automaticKey) private var updatesAutomatic = true
    @StateObject private var updates = UpdateChecker.shared
    @State private var showSignIn = false
    @State private var anisetteReset = false
    @State private var language = AppLanguage.current
    @State private var languageChanged = false
    @State private var reporting = false
    @State private var certificateName = CertificateName.current
    @State private var sourceURLs: [StoreApp: String] = Dictionary(uniqueKeysWithValues: StoreApp.allCases.map {
        ($0, UserDefaults.standard.string(forKey: $0.sourceDefaultsKey) ?? $0.defaultSourceURL.absoluteString)
    })

    var body: some View {
        NavigationStack {
            List {
                Section { accountRow }.auroraRow()

                Section {
                    row("Fix My Connection", icon: .init("repairassistant", symbol: "stethoscope", color: .green), value: healthValue) {
                        HealthCheckView { dismiss() }
                    }
                } footer: {
                    Text("Checks everything an install needs and helps you fix what's wrong.")
                }
                .auroraRow()

                Section {
                    row("VPN", icon: .init("vpn", symbol: "network.badge.shield.half.filled", color: .blue),
                        value: vpnActive ? String(localized: "Connected") : String(localized: "Not connected")) {
                        page("VPN") { vpnCard }
                    }
                    row("Connection Details", icon: .init("network", symbol: "point.3.connected.trianglepath.dotted", color: .blue)) {
                        ConnectionDetailsView()
                    }
                    row("Developer Mode", icon: .init("developer-tools", symbol: "hammer.fill", color: .gray)) {
                        page("Developer Mode") { DeveloperModeCard() }
                    }
                    row("Anisette", icon: .init("secure-element", symbol: "server.rack", color: .purple), value: anisetteValue) {
                        page("Anisette") { anisetteCard }
                    }
                }
                .auroraRow()

                Section {
                    row("Refreshing", icon: .init("background-app-refresh", symbol: "arrow.clockwise", color: .green),
                        value: autoRefresh.enabled ? String(localized: "Automatic") : String(localized: "By hand")) {
                        page("Refreshing") { refreshCard }
                    }
                    row("Sources", icon: .init("app-installation", symbol: "shippingbox.fill", color: .orange)) {
                        page("Sources") { sourcesCard }
                    }
                    row("Downloaded IPAs", icon: .init("storage", symbol: "internaldrive.fill", color: .gray)) {
                        StorageView()
                    }
                    row("Installing", icon: .init("installing", symbol: "square.and.arrow.down.fill", color: .blue)) {
                        page("Installing") { installingCard }
                    }
                    row("Certificate Name", icon: .init("person-passkey", symbol: "checkmark.seal.fill", color: .teal), value: certificateName) {
                        page("Certificate Name") { certificateCard }
                    }
                }
                .auroraRow()

                Section {
                    languageRow
                    row("Updates", icon: .init("software-update", symbol: "gear.badge", color: .gray),
                        value: updatesAutomatic ? String(localized: "Automatic") : String(localized: "By hand")) {
                        page("Updates") { updatesCard }
                    }
                    row("Background Keep-Alive", icon: .init("battery", symbol: "bolt.horizontal.fill", color: .yellow)) {
                        page("Background Keep-Alive") { keepAliveCard }
                    }
                    row("Backup & Restore", icon: .init("icloud-backup", symbol: "externaldrive.fill", color: .indigo)) {
                        BackupView()
                    }
                    row("Error Help", icon: .init("error-help", symbol: "questionmark.circle.fill", color: .orange)) {
                        ErrorHelpView()
                    }
                    row("Logs", icon: .init("analytics-and-improvements", symbol: "terminal.fill", color: .gray)) {
                        page("Logs") { logsCard }
                    }
                }
                .auroraRow()
            }
            .listSectionSpacing(22)
            .auroraListBackground()
            .navigationTitle(String(localized: "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .task {
                await anisette.refresh()
                syncAnisetteChoice()
            }
            .onAppear {
                syncAnisetteChoice()
                syncAccounts()
                vpnActive = LoopbackVPN.isActive
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { vpnActive = LoopbackVPN.isActive }
            }
            .sheet(isPresented: $showVPNGuide, onDismiss: { vpnActive = LoopbackVPN.isActive }) {
                VPNGuideView().auroraTheme()
            }
            .onChange(of: account.phase) { _, _ in syncAccounts() }
            .fullScreenCover(isPresented: $showSignIn) {
                SignInSheet(anisetteURL: install.anisetteURL, email: addingAccount ? "" : AppleIDStore.email) { credentials, remember in
                    account.load(with: credentials, remember: remember)
                }
                .auroraTheme()
            }
            .fullScreenCover(item: $account.twoFactor) { prompt in
                TwoFactorSheet(prompt: prompt) { account.respond($0) }
                    .auroraTheme()
            }
        }
    }

    // MARK: - Rows

    /// The Apple ID in use, at the top like in iOS Settings.
    private var accountRow: some View {
        NavigationLink {
            page("Apple IDs") { appleIDCard }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 52))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Aurora.sky)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(appleID.isEmpty ? String(localized: "Sign in") : appleID)
                        .font(.title3.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(accounts.count > 1 ? String(localized: "\(accounts.count) Apple IDs saved") : String(localized: "Apple ID for signing apps"))
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func row<Destination: View>(_ title: LocalizedStringKey, icon: SettingsIcon, value: String? = nil,
                                        @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 14) {
                icon
                Text(title)
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .foregroundStyle(Aurora.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
    }

    private func page<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        AuroraScreen(content: content)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    private var healthValue: String? {
        guard health.lastRun != nil, !health.running else { return nil }
        return health.problems == 0 ? String(localized: "All good") : String(localized: "Needs fixing")
    }

    private var anisetteValue: String {
        let chosen = install.anisetteURL
        if chosen == AnisetteServers.automatic { return String(localized: "Automatic") }
        return anisette.name(for: chosen) ?? String(localized: "Custom")
    }

    // MARK: - Apple ID

    private var appleIDCard: some View {
        CardSection(title: "Apple IDs", symbol: "person.fill") {
            if accounts.isEmpty {
                InfoRow(title: "Account", value: String(localized: "Not signed in"))
            }
            ForEach(accounts, id: \.self) { saved in
                savedAccountRow(saved)
            }
            accountStatus

            HStack(spacing: 10) {
                Button {
                    addingAccount = false
                    if let saved = account.savedCredentials {
                        account.load(with: saved)
                    } else {
                        showSignIn = true
                    }
                } label: {
                    Label(signInTitle, systemImage: "person.badge.key.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(AltLoadButtonStyle())
                .disabled(account.isBusy)

                Button {
                    addingAccount = true
                    showSignIn = true
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .buttonStyle(AltLoadButtonStyle(prominent: false))
                .disabled(account.isBusy)
                .accessibilityLabel(String(localized: "Add Apple ID"))
            }
            footnote(String(localized: "The checked Apple ID is used by default. Each app keeps the one that signed it."))
        }
    }

    /// One saved Apple ID: tap to make it the default, or forget it.
    private func savedAccountRow(_ saved: String) -> some View {
        let isDefault = saved.caseInsensitiveCompare(appleID) == .orderedSame
        return HStack(spacing: 12) {
            Button {
                guard !isDefault else { return }
                AppleIDStore.email = saved
                account.signOut()
                syncAccounts()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isDefault ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isDefault ? Aurora.accent : Aurora.secondaryText)
                    Text(saved)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(account.isBusy)
            .accessibilityLabel(isDefault ? String(localized: "\(saved), default") : String(localized: "Use \(saved) by default"))

            Button(role: .destructive) {
                AppleIDStore.remove(saved)
                if isDefault { account.signOut() }
                syncAccounts()
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .tint(Aurora.danger)
            .disabled(account.isBusy)
            .accessibilityLabel(String(localized: "Forget \(saved)"))
        }
        .frame(minHeight: 36)
    }

    private func syncAccounts() {
        appleID = AppleIDStore.email
        accounts = AppleIDStore.accounts
    }

    private var signInTitle: String {
        switch account.phase {
        case .loaded: String(localized: "Check Again")
        case .loading: String(localized: "Signing In…")
        default: appleID.isEmpty ? String(localized: "Sign In") : String(localized: "Sign In Again")
        }
    }

    @ViewBuilder
    private var accountStatus: some View {
        switch account.phase {
        case .signedOut:
            EmptyView()
        case .loading(let stage):
            HStack(spacing: 10) {
                ProgressView()
                Text(stage).font(.subheadline).foregroundStyle(Aurora.secondaryText)
            }
        case .loaded:
            Label(account.overview.map { String(localized: "Signed in · \($0.team.name)") } ?? String(localized: "Signed in"), systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Aurora.success)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label(String(localized: "Sign-in failed"), systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Aurora.danger)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(Aurora.secondaryText)
                    .textSelection(.enabled)
                    .lineLimit(8)
            }
        }
    }

    // MARK: - Certificate name

    private var certificateCard: some View {
        CardSection(title: "Certificate Name", symbol: "checkmark.seal.fill") {
            TextField(CertificateName.defaultName, text: $certificateName)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .inputField()
                .onChange(of: certificateName) { _, value in
                    if value.count > CertificateName.maxLength {
                        certificateName = String(value.prefix(CertificateName.maxLength))
                    }
                }
                .onSubmit(saveCertificateName)
                .onDisappear(perform: saveCertificateName)
            footnote(String(localized: "The name your Apple ID shows for the development certificate AltLoad requests. Changing it makes AltLoad request a new certificate on the next install or refresh. Free Apple IDs only get a few, so AltLoad may ask you to revoke one."))
        }
    }

    private func saveCertificateName() {
        CertificateName.current = certificateName
        certificateName = CertificateName.current
    }

    // MARK: - Anisette

    private var anisetteCard: some View {
        CardSection(title: "Anisette", symbol: "server.rack") {
            HStack {
                Text("Server").foregroundStyle(Aurora.secondaryText)
                if anisette.isLoading { ProgressView() }
                Spacer()
                Picker(String(localized: "Server"), selection: $anisetteChoice) {
                    Text("Automatic").tag(AnisetteServers.automatic)
                    Divider()
                    ForEach(anisette.servers) { server in
                        Text(server.name).tag(server.address)
                    }
                    Text("Custom…").tag(Self.customTag)
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            .onChange(of: anisetteChoice) { _, choice in
                if choice != Self.customTag { install.anisetteURL = choice }
            }

            if anisetteChoice == Self.customTag {
                TextField("https://…", text: $install.anisetteURL)
                    .font(.footnote.monospaced())
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .inputField()
            } else if anisetteChoice != AnisetteServers.automatic {
                InfoRow(title: "Address", value: install.anisetteURL, monospaced: true)
            }

            Button {
                AnisetteServers.resetProvisioning()
                anisetteReset = true
            } label: {
                Label(anisetteReset ? String(localized: "Anisette Data Reset") : String(localized: "Reset Anisette Data"),
                      systemImage: anisetteReset ? String(localized: "checkmark") : "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            .disabled(anisetteReset)

            footnote(String(localized: "Apple needs this to sign in. The server never sees your password. Reset if sign-in keeps failing."))
        }
    }

    // MARK: - the loopback VPN

    private var vpnCard: some View {
        CardSection(title: "VPN", symbol: "network.badge.shield.half.filled") {
            InfoRow(title: "Status", value: vpnActive ? "Connected" : "Not connected")
            TextField("10.7.0.1", text: $targetIP)
                .font(.subheadline.monospaced())
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .inputField()
                .onChange(of: targetIP) { _, value in LoopbackVPN.targetIP = value }
            Button {
                // The guide can't open behind Settings, so it opens from here.
                if LoopbackVPN.usesShortcut { LoopbackVPN.turnOn() } else { showVPNGuide = true }
            } label: {
                Label(LoopbackVPN.actionTitle, systemImage: "power")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            Button {
                checkingLoopback = true
                Task {
                    loopback = await LoopbackCheck.run()
                    vpnActive = LoopbackVPN.isActive
                    checkingLoopback = false
                }
            } label: {
                Label(checkingLoopback ? String(localized: "Checking…") : String(localized: "Check Loopback"), systemImage: "stethoscope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            .disabled(checkingLoopback)
            if let loopback {
                VStack(alignment: .leading, spacing: 4) {
                    Label(loopback.title, systemImage: loopback.isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(loopback.isGood ? Aurora.success : Aurora.danger)
                    footnote(loopback.detail)
                }
            }
            Toggle(String(localized: "Pause to switch VPNs"), systemImage: "arrow.left.arrow.right", isOn: $pausesForVPN)
                .frame(minHeight: 44)
            footnote(String(localized: "For when you need another VPN to reach Apple. AltLoad does everything from Apple first, then waits while you switch to its tunnel. Automatic refreshes don't pause."))
            footnote(String(localized: "Installs go through the AltLoad tunnel in WireGuard, which loops this address back into the iPhone. AltLoad answers the tunnel itself, so nothing leaves your phone. Only change the address if you changed the tunnel."))
        }
    }

    // MARK: - Sources

    private var sourcesCard: some View {
        CardSection(title: "Sources", symbol: "shippingbox.fill") {
            ForEach(StoreApp.allCases) { store in
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.name)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Aurora.secondaryText)
                    TextField("https://…", text: sourceBinding(store))
                        .font(.footnote.monospaced())
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .inputField()
                        .onSubmit { saveSource(store) }
                }
            }
            Button {
                for store in StoreApp.allCases {
                    sourceURLs[store] = store.defaultSourceURL.absoluteString
                    saveSource(store)
                }
            } label: {
                Label(String(localized: "Use Official Sources"), systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            footnote(String(localized: "AltLoad installs the newest build each source lists. If SideStore's source or repository is down, it falls back to a mirror, its GitHub releases and then a known-good build."))
        }
    }

    private var refreshCard: some View {
        CardSection(title: "Refreshing", symbol: "arrow.clockwise") {
            HStack {
                Text("Method").foregroundStyle(Aurora.secondaryText)
                Spacer()
                Picker(String(localized: "Method"), selection: $refreshMode) {
                    ForEach(RefreshMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
            .font(.subheadline)
            .frame(minHeight: 44)
            footnote((RefreshMode(rawValue: refreshMode) ?? .smart).detail)
            Toggle(String(localized: "Refresh apps automatically"), systemImage: "arrow.clockwise", isOn: $autoRefresh.enabled)
                .frame(minHeight: 44)
            if autoRefresh.enabled {
                HStack(spacing: 10) {
                    Text(autoRefresh.running
                         ? String(localized: "Checking…")
                         : autoRefresh.lastRun.map { String(localized: "Last checked \($0.formatted(.relative(presentation: .named)))") } ?? String(localized: "Not checked yet"))
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                    Spacer()
                    Button(String(localized: "Check Now")) {
                        Task { await autoRefresh.run() }
                    }
                    .font(.footnote.weight(.semibold))
                    .disabled(autoRefresh.running || install.isBusy)
                }
            }
            footnote(String(localized: "Refreshes apps that expire within two days or whose certificate was revoked. Needs the VPN on and the Apple ID password saved."))
            Toggle(String(localized: "Expiry reminders"), systemImage: "bell", isOn: $reminds)
                .frame(minHeight: 44)
            if reminds {
                HStack {
                    Text("Remind me").foregroundStyle(Aurora.secondaryText)
                    Spacer()
                    Picker(String(localized: "Remind me"), selection: $remindsBefore) {
                        ForEach(Array(ExpiryReminder.choices), id: \.self) { days in
                            Text(days == 1 ? String(localized: "1 day before") : String(localized: "\(days) days before")).tag(days)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
                .font(.subheadline)
                .frame(minHeight: 44)
            }
            footnote(String(localized: "A notification before an app stops opening, also when automatic refresh is off."))
            Toggle(String(localized: "App update notifications"), systemImage: "arrow.down.app", isOn: $tellsUpdates)
                .frame(minHeight: 44)
            footnote(String(localized: "Looks for newer versions of your apps in the background and tells you once about each."))
            NavigationLink { RefreshHistoryView() } label: {
                Label(String(localized: "Refresh History"), systemImage: "clock.arrow.circlepath")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
        }
        .onChange(of: tellsUpdates) { _, on in
            autoRefresh.schedule()
            if on { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        }
        .onChange(of: reminds) { install.rescheduleReminders() }
        .onChange(of: remindsBefore) { install.rescheduleReminders() }
    }

    private var installingCard: some View {
        CardSection(title: "Installing", symbol: "square.and.arrow.down.fill") {
            Toggle(String(localized: "Open After Install"), systemImage: "arrow.up.forward.app", isOn: $opensAfter)
                .frame(minHeight: 44)
            footnote(String(localized: "Opens an app as soon as it's installed. Apps other than the stores need the Developer Disk Image, which AltLoad downloads."))
            Toggle(String(localized: "Check Apps from Sources"), systemImage: "checkmark.shield", isOn: $reviews)
                .frame(minHeight: 44)
            footnote(String(localized: "Shows what an app may use, and whether it's the file its source describes, before it's installed. You're only asked again when something changes."))
            Toggle(String(localized: "Simple Icons"), systemImage: "square.grid.2x2", isOn: $simpleIcons)
                .frame(minHeight: 44)
            footnote(String(localized: "Shows plain blue icons in AltLoad instead of each app's own."))
        }
    }

    private var keepAliveCard: some View {
        CardSection(title: "Background Keep-Alive", symbol: "bolt.horizontal.fill") {
            Toggle(String(localized: "Silent audio"), systemImage: "speaker.wave.2", isOn: $pairing.keepAliveAudio)
                .frame(minHeight: 44)
            Toggle(String(localized: "Location"), systemImage: "location", isOn: $pairing.keepAliveLocation)
                .frame(minHeight: 44)
            footnote(String(localized: "Turn one on if the Live Activity doesn't start while you pair from Settings."))
        }
    }

    private var updatesCard: some View {
        CardSection(title: "Updates", symbol: "arrow.down.circle") {
            InfoRow(title: "Version", value: updates.currentVersion)
            Toggle(String(localized: "Check for updates automatically"), systemImage: "arrow.clockwise", isOn: $updatesAutomatic)
                .frame(minHeight: 44)
            footnote(String(localized: "When AltLoad opens, it looks on GitHub for a new version, or for new fixes to the one you have."))
            Button { checkForUpdates() } label: {
                Label(updates.checking ? String(localized: "Checking…") : String(localized: "Check Now"), systemImage: "arrow.down.circle")
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            .disabled(updates.checking)
            if let result = updates.result { footnote(result) }
        }
    }

    /// The announcement is an alert behind Settings, so Settings closes when there is one.
    private func checkForUpdates() {
        Task {
            await updates.checkNow()
            if updates.result == nil { dismiss() }
        }
    }

    private var languageRow: some View {
        HStack(spacing: 14) {
            SettingsIcon("language", symbol: "globe", color: .blue)
            Picker(String(localized: "Language"), selection: $language) {
                Text("Same as iPhone").tag("")
                ForEach(AppLanguage.all, id: \.code) { Text($0.name).tag($0.code) }
            }
            .pickerStyle(.menu)
            .tint(Aurora.secondaryText)
        }
        .onChange(of: language) { _, code in
            AppLanguage.current = code
            languageChanged = true
        }
        .alert(String(localized: "Close AltLoad?"), isPresented: $languageChanged) {
            Button(String(localized: "Close AltLoad")) { AppLanguage.closeApp() }
                .disabled(install.isBusy)
            Button(String(localized: "Later"), role: .cancel) {}
        } message: {
            Text("The language changes the next time AltLoad opens.")
        }
    }

    private var logsCard: some View {
        CardSection(title: "Logs", symbol: "terminal.fill") {
            LogBox()
            Button { reporting = true } label: {
                Label(String(localized: "Report a Problem"), systemImage: "exclamationmark.bubble").frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            .problemReport(isPresented: $reporting)
        }
    }

    // MARK: - Helpers

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Aurora.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func syncAnisetteChoice() {
        let current = install.anisetteURL
        if current == AnisetteServers.automatic || anisette.servers.contains(where: { $0.address == current }) {
            anisetteChoice = current
        } else {
            anisetteChoice = Self.customTag
        }
    }

    private func sourceBinding(_ store: StoreApp) -> Binding<String> {
        Binding(get: { sourceURLs[store] ?? "" }, set: { sourceURLs[store] = $0 })
    }

    private func saveSource(_ store: StoreApp) {
        let trimmed = (sourceURLs[store] ?? "").trimmingCharacters(in: .whitespaces)
        if trimmed == store.defaultSourceURL.absoluteString || trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: store.sourceDefaultsKey)
        } else {
            UserDefaults.standard.set(trimmed, forKey: store.sourceDefaultsKey)
        }
        Task { await install.loadCatalog(store) }
    }
}
