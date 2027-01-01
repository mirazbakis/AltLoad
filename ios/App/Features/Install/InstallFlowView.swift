import SwiftUI

/// Full-screen install flow, SideStore style: sign in → download → the loopback VPN →
/// sign & install → done. Presented over every tab by RootView, so Install and
/// refreshing an installed app share it.
struct InstallFlowView: View {
    let target: InstallTarget
    var onGoToPair: () -> Void = {}

    @ObservedObject private var controller = InstallController.shared
    @ObservedObject private var pairings = PairingStore.shared
    @ObservedObject private var mobileData = MobileDataLink.shared
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var vpnGuide = VPNGuide.shared

    @State private var email = InstallController.shared.flowAppleID ?? AppleIDStore.email
    @State private var password = ""
    @ObservedObject private var certStore = CertStore.shared
    @State private var showCertPicker = false
    @State private var showCustomize = false
    @State private var customized = false
    /// The extensions in a custom IPA, and how many of them stay.
    @State private var extensions: [String] = []
    @State private var keptExtensions = 0
    @State private var choosingExtensions = false
    @State private var remember = true
    @State private var checkingConnection = false
    @ObservedObject private var queue = InstallQueue.shared
    @State private var reporting = false
    @State private var logCopied = false
    @ObservedObject private var jit = JITCenter.shared
    @AppStorage(ExtensionsMode.defaultsKey) private var extensionsRaw = ExtensionsMode.keep.rawValue
    @AppStorage(SignInHandover.defaultsKey) private var handOver = true
    @AppStorage(AppOpener.afterInstallKey) private var opensAfter = false
    @State private var showAdvanced = false
    @State private var makingRoom = false
    @FocusState private var focus: Field?

    private enum Field { case email, password }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBackground()
                ScrollView {
                    VStack(spacing: 26) {
                        header
                        step
                            .id(phaseKey)
                            .transition(.blurReplace.combined(with: .scale(0.97)))
                    }
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) {
                    actions
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { controller.finish() }
                        .disabled(controller.isBusy)
                }
            }
        }
        .interactiveDismissDisabled()
        .sheet(isPresented: Binding(get: { mobileData.step != nil }, set: { _ in })) {
            MobileDataSheet().auroraTheme()
        }
        .fullScreenCover(item: $controller.twoFactor) { prompt in
            TwoFactorSheet(prompt: prompt) { controller.respond($0) }
                .auroraTheme()
        }
        .fullScreenCover(item: $controller.revoke) { prompt in
            RevokeSheet(prompt: prompt) { controller.respond($0) }
                .auroraTheme()
        }
        .onAppear {
            if controller.keepsSigned { showAdvanced = true }
            if password.isEmpty, !email.isEmpty, let saved = AppleIDStore.password(for: email) {
                password = saved
            }
        }
        .sheet(isPresented: $makingRoom) {
            AppLimitSheet { controller.reset() }.auroraTheme()
        }
        .sheet(isPresented: $vpnGuide.isPresented) {
            VPNGuideView {
                controller.resumeWhenVPNReady()
                controller.resumeIfTunnelIsUp()
            }.auroraTheme()
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from the loopback VPN with the VPN on: carry on automatically.
            if phase == .active {
                controller.resumeWhenVPNReady()
                controller.resumeIfTunnelIsUp()
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.2), value: controller.phase)
        .sensoryFeedback(trigger: controller.phase) { _, newPhase in
            switch newPhase {
            case .success: return .success
            case .failed: return .error
            default: return nil
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 14) {
            AppIconView(url: iconURL, symbol: symbol, size: 104)
                .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
            VStack(spacing: 4) {
                Text(target.title)
                    .font(.title.bold())
                    .foregroundStyle(Aurora.frost)
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Aurora.secondaryText)
                    .multilineTextAlignment(.center)
                if queue.isActive {
                    Text(String(localized: "App \(queue.position) of \(queue.total)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Aurora.frost)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Aurora.raised, in: .capsule)
                }
            }
        }
        .padding(.top, 8)
    }

    private var replacesItself: Bool {
        target.store == .altload && SelfApp.current != nil && controller.otherDevice == nil
    }

    private var iconURL: URL? {
        target.store.flatMap { controller.releases[$0]?.iconURL } ?? (queue.isActive ? queue.current?.iconURL : nil)
    }

    private var symbol: String {
        target.store?.fallbackSymbol ?? "doc.zipper"
    }

    private var subtitle: String {
        switch target {
        case .store(let store):
            if let release = controller.flowRelease ?? controller.releases[store] {
                return String(localized: "Version \(release.version) · \(store.tagline)")
            }
            return store.tagline
        case .ipa:
            return String(localized: "Signed with your Apple ID")
        }
    }

    private var navigationTitle: String {
        switch controller.phase {
        case .success: String(localized: "Installed")
        case .failed: String(localized: "Install Failed")
        case .idle: actionVerb
        default: String(localized: "Installing")
        }
    }

    private var actionVerb: String {
        guard let store = target.store else { return String(localized: "Sign & Install") }
        guard controller.isOnDevice(store) else { return String(localized: "Install") }
        if let picked = controller.flowRelease, picked.version != controller.installedVersion(store) { return String(localized: "Install") }
        return controller.updateAvailable(store) ? String(localized: "Update") : String(localized: "Refresh")
    }

    // MARK: - Steps

    @ViewBuilder
    private var step: some View {
        switch controller.phase {
        case .idle:
            if pairings.selfPairing == nil && controller.otherDevice == nil {
                GlassCard(tint: Aurora.danger) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(String(localized: "Pair this iPhone first"), systemImage: "link.badge.plus")
                            .font(.headline)
                        Text("AltLoad needs this iPhone's pairing file to talk to it, the way a computer would.")
                            .font(.subheadline)
                            .foregroundStyle(Aurora.secondaryText)
                    }
                }
            } else {
                signInForm
            }

        case .checking:
            stepsCard(detail: String(localized: "Getting ready…"))

        case .downloading:
            stepsCard(detail: String(localized: "Downloading \(target.title)…"))

        case .needsVPN:
            VStack(spacing: 16) {
                stepsCard(detail: nil)
                GlassCard(tint: Aurora.accent) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(String(localized: "Turn on the VPN"), systemImage: "network.badge.shield.half.filled")
                            .font(.headline)
                        Text("The AltLoad tunnel in WireGuard loops \(LoopbackVPN.targetIP) back into this iPhone, so AltLoad can reach it like a computer would. AltLoad answers the tunnel itself, only that one address goes through it, and your normal internet traffic isn't affected.")
                            .font(.subheadline)
                            .foregroundStyle(Aurora.secondaryText)
                        if !LoopbackVPN.wasSetUp {
                            Text("First time? Tap Set Up VPN. It takes a minute with the free WireGuard app.")
                                .font(.footnote)
                                .foregroundStyle(Aurora.secondaryText)
                        }
                    }
                }
            }

        case .switchVPN(let need):
            VStack(spacing: 16) {
                stepsCard(detail: nil)
                GlassCard(tint: Aurora.accent) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(need == .tunnel ? String(localized: "Switch to the AltLoad tunnel") : String(localized: "Switch to your own VPN"),
                              systemImage: "arrow.left.arrow.right")
                            .font(.headline)
                        Text(need == .tunnel
                             ? String(localized: "Turn your own VPN off and the AltLoad tunnel in WireGuard on. Everything from Apple is done; the rest happens on this iPhone.")
                             : String(localized: "Turn the AltLoad tunnel off and the VPN you need for Apple on, then continue. AltLoad says when to switch back."))
                            .font(.subheadline)
                            .foregroundStyle(Aurora.secondaryText)
                    }
                }
            }

        case .working(let stage, _):
            stepsCard(detail: stage)

        case .success(let app):
            VStack(spacing: 18) {
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(app.name) \(app.version) is on your Home Screen")
                            .font(.headline)
                        if let duration = controller.lastInstallDuration {
                            let formatted = duration.formatted(.number.precision(.fractionLength(1)))
                            Label(String(localized: "Installed in \(formatted) seconds"), systemImage: "bolt.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Aurora.success)
                        }
                        if let expiration = app.expiration {
                            Text("Signed until \(expiration.formatted(date: .abbreviated, time: .shortened)). AltLoad reminds you before then.")
                                .font(.subheadline)
                                .foregroundStyle(Aurora.secondaryText)
                        }
                        if app.store == .altstore || app.store == .altstoreBeta {
                            Label(String(localized: "To let AltStore refresh apps by itself, open AltStore › Settings › Set up Remote AltServer. AltLoad already gave it this iPhone's pairing file, so it skips pairing. Until then, AltLoad works as its AltServer."), systemImage: "server.rack")
                                .font(.footnote)
                                .foregroundStyle(Aurora.mist)
                        }
                        if app.store?.isSideStore == true {
                            Label(String(localized: "SideStore refreshes apps by itself. Keep the VPN on when it does."), systemImage: "arrow.triangle.2.circlepath")
                                .font(.footnote)
                                .foregroundStyle(Aurora.mist)
                        }
                        if app.store?.needsJIT == true {
                            Label(String(localized: "\(app.name) needs JIT to run. Open it with JIT here, or from Tools › JIT, each time."), systemImage: "bolt.fill")
                                .font(.footnote)
                                .foregroundStyle(Aurora.mist)
                        }
                        if let note = controller.pairingNote {
                            Label(note, systemImage: "doc.badge.gearshape")
                                .font(.footnote)
                                .foregroundStyle(Aurora.mist)
                        }
                        ForEach(controller.notes, id: \.self) { note in
                            Label(note, systemImage: "checkmark.seal")
                                .font(.footnote)
                                .foregroundStyle(Aurora.mist)
                        }
                        Text("First launch: if iOS says the developer isn't trusted, open **Settings › General › VPN & Device Management**, tap your Apple ID and choose **Trust**.")
                            .font(.footnote)
                            .foregroundStyle(Aurora.secondaryText)
                    }
                }
            }

        case .failed(let message):
            VStack(spacing: 18) {
                GlassCard(tint: Aurora.danger) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(String(localized: "Stopped at: \(controller.step.title(for: target))"), systemImage: controller.step.symbol)
                            .font(.subheadline.weight(.semibold))
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Aurora.secondaryText)
                            .textSelection(.enabled)
                    }
                }
                if let help = ErrorHelp.matching(message) {
                    GlassCard { ErrorHelpRow(help: help) }
                }
            }
        }
    }

    /// Progress bar over every step (the loopback VPN, device link, sign in, sign, install…)
    /// with a checklist underneath.
    private func stepsCard(detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(controller.step.title(for: target))
                    .font(.headline)
                    .contentTransition(.opacity)
                Spacer()
                Text(controller.overallProgress.formatted(.percent.precision(.fractionLength(0))))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Aurora.secondaryText)
                    .contentTransition(.numericText())
            }

            GlassProgressBar(value: controller.overallProgress)

            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Aurora.secondaryText)
                    .lineLimit(2)
                    .contentTransition(.opacity)
            }

            VStack(alignment: .leading, spacing: 12) {
                ForEach(controller.steps) { item in
                    stepRow(item)
                }
            }
            .padding(.top, 2)

            Text(replacesItself
                 ? String(localized: "AltLoad closes by itself to finish. Open it again after a few seconds.")
                 : String(localized: "Keep AltLoad open until this finishes."))
                .font(.caption)
                .foregroundStyle(Aurora.secondaryText)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
        .animation(.spring(duration: 0.4), value: controller.step)
    }

    private func stepRow(_ item: InstallStep) -> some View {
        let current = controller.step
        let waitingForVPN = (controller.phase == .needsVPN || controller.phase == .switchVPN(.tunnel)) && item == .vpn
        return HStack(spacing: 12) {
            ZStack {
                if controller.isDone(item) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Aurora.success)
                } else if item == current {
                    if waitingForVPN {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Aurora.sky)
                    } else {
                        ProgressRing(value: controller.stepFraction, lineWidth: 3, size: 20, showsPercent: false)
                    }
                } else {
                    Image(systemName: item.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Aurora.secondaryText.opacity(0.6))
                }
            }
            .frame(width: 24, height: 24)

            Text(item.title(for: target))
                .font(.subheadline.weight(item == current ? .semibold : .regular))
                .foregroundStyle(item != current && !controller.isDone(item) ? Aurora.secondaryText : Aurora.frost)
            Spacer(minLength: 0)
            if item == current, let fraction = controller.stepFraction {
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Aurora.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Sign in

    /// Switches between saved Apple IDs, or clears the form for another one.
    @ViewBuilder
    private var accountMenu: some View {
        let saved = AppleIDStore.accounts
        if !saved.isEmpty {
            Menu {
                ForEach(saved, id: \.self) { account in
                    Button {
                        email = account
                        password = AppleIDStore.password(for: account) ?? ""
                    } label: {
                        if account.caseInsensitiveCompare(email) == .orderedSame {
                            Label(account, systemImage: "checkmark")
                        } else {
                            Text(account)
                        }
                    }
                }
                Divider()
                Button(String(localized: "Use Another Apple ID"), systemImage: "person.badge.plus") {
                    email = ""
                    password = ""
                    focus = .email
                }
            } label: {
                Label(String(localized: "Switch"), systemImage: "person.2.fill")
                    .font(.footnote.weight(.semibold))
            }
            .accessibilityLabel(String(localized: "Switch Apple ID"))
        }
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Custom IPAs can be signed with a picked certificate instead of an Apple ID.
            if target.takesCertificate { signingSourcePicker }
            if target.customIPA != nil { customizeRow }
            if target.takesCertificate { Spacer().frame(height: 0) }

            if let cert = controller.signingCert {
                certSigningCard(cert)
            } else {
                HStack {
                    SectionLabel(title: "Apple ID")
                    Spacer()
                    accountMenu
                }
                VStack(spacing: 0) {
                    TextField(String(localized: "Apple ID email"), text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                        .onChange(of: email) { _, value in
                            if let saved = AppleIDStore.password(for: value) { password = saved }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                    Divider()
                        .overlay(Color.white.opacity(0.15))
                        .padding(.horizontal, 16)
                    SecureField(String(localized: "Password"), text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(start)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                    Divider()
                        .overlay(Color.white.opacity(0.15))
                        .padding(.horizontal, 16)
                    Toggle(String(localized: "Remember password"), isOn: $remember)
                        .font(.system(size: 17, weight: .semibold))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                    if let store = target.store, store.takesSignIn {
                        Divider()
                            .overlay(Color.white.opacity(0.15))
                            .padding(.horizontal, 16)
                        Toggle(String(localized: "Sign in to \(store.name) too"), isOn: $handOver)
                            .font(.system(size: 17, weight: .semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 50)
                    }
                }
                .cardSurface(radius: 18)
            }

            advancedOptions
                .padding(.top, 8)

            appIDWarning

            if controller.signingCert == nil {
                (Text("Your password goes only to Apple, and a remembered one stays in this iPhone's Keychain. Apple also needs device-identity headers (\"anisette\"), which AltLoad gets from \(anisetteHost). \(limitNote)")
                    + Text(verbatim: handedOverNote))
                    .font(.system(size: 13))
                    .foregroundStyle(Aurora.secondaryText)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("AltLoad signs \(target.title) with this certificate and installs it on this iPhone. No Apple ID or sign-in needed.")
                    .font(.system(size: 13))
                    .foregroundStyle(Aurora.secondaryText)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(isPresented: $showCertPicker) {
            CertPickerSheet { cert in controller.signingCert = cert }
                .auroraTheme()
        }
    }

    /// For a custom IPA: choose the Apple ID, an imported certificate, or pick one
    /// from the AltLoad Installs.
    private var signingSourcePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Sign with")
            Menu {
                Button {
                    controller.signingCert = nil
                } label: {
                    Label(String(localized: "Your Apple ID"),
                          systemImage: controller.signingCert == nil ? "checkmark" : "person.crop.circle")
                }
                if !certStore.certs.isEmpty {
                    Divider()
                    ForEach(certStore.certs) { cert in
                        Button {
                            controller.signingCert = cert
                        } label: {
                            if controller.signingCert == cert {
                                Label(cert.name, systemImage: "checkmark")
                            } else {
                                Text(cert.name)
                            }
                        }
                    }
                }
                Divider()
                Button {
                    showCertPicker = true
                } label: {
                    Label(String(localized: "Pick a certificate from the AltLoad Installs"), systemImage: "square.and.arrow.down")
                }
            } label: {
                optionLabel("signature",
                            controller.signingCert?.name ?? String(localized: "Your Apple ID"),
                            controller.signingCert == nil
                                ? String(localized: "Signs \(target.title) with your Apple ID.")
                                : String(localized: "Signs \(target.title) with this certificate."))
            }
            .buttonStyle(.plain)
            .cardSurface(radius: 18)
        }
    }

    /// Opens the changes to a custom IPA. A store's are under Advanced Options.
    @ViewBuilder
    private var customizeRow: some View {
        if let url = target.customIPA {
            Button { showCustomize = true } label: {
                optionLabel("paintbrush.pointed.fill", String(localized: "Customize"),
                            customized
                                ? String(localized: "Your changes are added when it's signed.")
                                : String(localized: "Name, icon, bundle ID, tweaks, Info.plist and more."),
                            trailing: "chevron.forward")
            }
            .buttonStyle(.plain)
            .cardSurface(radius: 18)
            .onAppear { customized = !Customization.load(for: controller.workingIPA(url)).isEmpty }
            .task(id: url) {
                extensions = ExtensionPickerView.find(in: (try? await Customization.inspect(url).files) ?? [])
                countExtensions(url)
            }
            .fullScreenCover(isPresented: $showCustomize) {
                countExtensions(url)
            } content: {
                CustomizeView(ipa: controller.workingIPA(url)).auroraTheme()
            }
        }
    }

    private func certSigningCard(_ cert: PickedCertificate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Certificate")
            GlassCard {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title3)
                        .foregroundStyle(Aurora.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cert.name)
                            .font(.headline)
                            .lineLimit(2)
                        Text(cert.fromInstalls
                             ? String(localized: "From the AltLoad Installs")
                             : String(localized: "Imported certificate"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var handedOverNote: String {
        guard handOver, let store = target.store, store.takesSignIn else { return "" }
        return " " + String(localized: "\(store.name) on this iPhone gets it too, so you don't have to type it there.")
    }

    private var extensionsMode: ExtensionsMode {
        ExtensionsMode(rawValue: extensionsRaw) ?? .keep
    }

    /// The version and what happens to extensions, folded away until they're needed.
    private var advancedOptions: some View {
        VStack(spacing: 0) {
            if let store = target.store, !store.isNightly {
                versionPicker(store)
                optionDivider
            }
            Button {
                withAnimation(.spring(duration: 0.35)) { showAdvanced.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Aurora.accent)
                        .frame(width: 26)
                    Text("Advanced Options")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Aurora.frost)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Aurora.secondaryText)
                        .rotationEffect(.degrees(showAdvanced ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(showAdvanced ? String(localized: "Expanded") : String(localized: "Collapsed"))

            if showAdvanced {
                optionDivider
                extensionsPicker
                if !extensions.isEmpty, extensionsMode != .remove, let url = target.customIPA {
                    optionDivider
                    Button { choosingExtensions = true } label: {
                        optionLabel("checklist", String(localized: "Choose Extensions"),
                                    String(localized: "\(keptExtensions) of \(extensions.count) stay in the app"), trailing: "chevron.forward")
                    }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $choosingExtensions) {
                        countExtensions(url)
                    } content: {
                        ExtensionPickerView(ipa: controller.workingIPA(url), extensions: extensions).auroraTheme()
                    }
                }
                if controller.otherDevice == nil, let store = target.store, let key = Customization.key(for: store) {
                    optionDivider
                    Button { showCustomize = true } label: {
                        optionLabel("paintbrush.pointed.fill", String(localized: "Customize"),
                                    customized ? String(localized: "Your changes are added when it's signed.") : String(localized: "Name, icon, tweaks, Info.plist and more."),
                                    trailing: "chevron.forward")
                    }
                    .buttonStyle(.plain)
                    .onAppear { customized = !Customization.load(for: key).isEmpty }
                    .fullScreenCover(isPresented: $showCustomize) {
                        customized = !Customization.load(for: key).isEmpty
                    } content: {
                        CustomizeStoreView(store: store).auroraTheme()
                    }
                }
                if controller.otherDevice == nil, !queue.isActive {
                    optionDivider
                    Toggle(isOn: $opensAfter) { Text("Open After Install").font(.system(size: 17, weight: .semibold)).foregroundStyle(Aurora.frost) }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                    optionDivider
                    Toggle(isOn: $controller.keepsSigned) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Save the Signed IPA").font(.system(size: 17, weight: .semibold)).foregroundStyle(Aurora.frost)
                            Text("Share it once the install is done.").font(.caption).foregroundStyle(Aurora.secondaryText)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
            }
        }
        .cardSurface(radius: 18)
    }

    private func countExtensions(_ url: URL) {
        let options = Customization.load(for: controller.workingIPA(url))
        keptExtensions = extensions.filter { !options.removeFiles.contains($0) }.count
        customized = !options.isEmpty
    }

    /// Said before the install starts, when Apple's last count is new enough to know.
    @ViewBuilder
    private var appIDWarning: some View {
        if controller.signingCert == nil, email.caseInsensitiveCompare(CertificatesController.shared.appleID) == .orderedSame,
           TeamSettings.shared.isFreeTeam(for: email), let left = CertificatesController.shared.appIDsLeft,
           !controller.apps.contains(where: { $0.refreshTarget == target }) {
            let needed = 1 + (extensionsMode == .keep ? keptExtensions : 0)
            if needed > left {
                Label(String(localized: "This app needs \(needed) App IDs, and your Apple ID has \(left) left this week."), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Aurora.ember)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var optionDivider: some View {
        Divider()
            .overlay(Color.white.opacity(0.15))
            .padding(.horizontal, 16)
    }

    private func optionLabel(_ symbol: String, _ title: String, _ detail: String, trailing: String = "chevron.up.chevron.down") -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Aurora.accent)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Aurora.frost)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Aurora.secondaryText)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            Image(systemName: trailing)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Aurora.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(.rect)
    }

    /// Latest, or one of the older versions the source lists.
    private func versionPicker(_ store: StoreApp) -> some View {
        Menu {
            Picker(String(localized: "Version"), selection: $controller.flowRelease) {
                Text("Latest").tag(StoreRelease?.none)
                ForEach(versionChoices(store), id: \.version) { release in
                    Text(verbatim: release.version).tag(Optional(release))
                }
            }
        } label: {
            optionLabel("clock.arrow.circlepath",
                        controller.flowRelease.map { String(localized: "Version \($0.version)") } ?? String(localized: "Latest"),
                        controller.flowRelease == nil
                            ? String(localized: "Pick an older version to install instead.")
                            : String(localized: "Refreshes stay on this version. An older one may not open data from a newer one."))
        }
        .buttonStyle(.plain)
        .task { await controller.loadVersions(store) }
    }

    /// The listed versions, plus the pinned one if its source has dropped it since.
    private func versionChoices(_ store: StoreApp) -> [StoreRelease] {
        let listed = controller.versions[store] ?? []
        guard let picked = controller.flowRelease else { return listed }
        // The same version can be listed with new notes; the picker needs the exact value.
        guard let index = listed.firstIndex(where: { $0.version == picked.version }) else { return listed + [picked] }
        var choices = listed
        choices[index] = picked
        return choices
    }

    /// SideStore's three choices for widgets and other extensions inside the app.
    private var extensionsPicker: some View {
        Menu {
            Picker(String(localized: "App Extensions"), selection: $extensionsRaw) {
                ForEach(ExtensionsMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode.rawValue)
                }
            }
        } label: {
            optionLabel(extensionsMode.symbol, extensionsMode.title, extensionsMode.detail)
        }
        .buttonStyle(.plain)
    }

    private var anisetteHost: String {
        if controller.anisetteURL == AnisetteServers.automatic { return String(localized: "a public server that's working right now") }
        return URL(string: controller.anisetteURL)?.host() ?? controller.anisetteURL
    }

    private var limitNote: String {
        String(localized: "With a free Apple ID apps last 7 days.")
    }

    private var canStart: Bool {
        if controller.signingCert != nil { return true }
        return !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
    }

    private func start() {
        guard canStart else { return }
        focus = nil
        if let cert = controller.signingCert {
            controller.installWithCertificate(cert)
            return
        }
        controller.install(
            with: AppleIDCredentials(email: email.trimmingCharacters(in: .whitespaces), password: password),
            remember: remember)
    }

    // MARK: - Bottom actions

    @ViewBuilder
    private var actions: some View {
        switch controller.phase {
        case .idle:
            if pairings.selfPairing == nil {
                GlassActionButton(title: "Go to Pair", systemImage: "antenna.radiowaves.left.and.right", prominent: true) {
                    controller.finish()
                    onGoToPair()
                }
            } else {
                if controller.otherDevice == nil, controller.signingCert == nil, !AppLimit.full(for: email, target: target).isEmpty {
                    Button { makingRoom = true } label: {
                        Label(String(localized: "This Apple ID already has \(AppLimit.count) apps here. Tap to make room."), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Aurora.ember)
                    }
                    .buttonStyle(.plain)
                }
                GlassActionButton(title: LocalizedStringKey(actionVerb), systemImage: "signature", prominent: true, action: start)
                    .disabled(!canStart)
                    .opacity(canStart ? 1 : 0.55)
            }

        case .checking, .downloading, .working:
            GlassActionButton(title: "Cancel", systemImage: "xmark") { controller.cancel() }
                .disabled(controller.isCancelling)
                .opacity(controller.isCancelling ? 0.55 : 1)

        case .needsVPN:
            VStack(spacing: 12) {
                GlassActionButton(
                    title: LocalizedStringKey(LoopbackVPN.actionTitle),
                    systemImage: "power",
                    prominent: true
                ) {
                    LoopbackVPN.turnOn()
                }
                GlassActionButton(title: "It's On, Continue", systemImage: "arrow.forward") {
                    controller.resumeAfterVPN(skipCheck: true)
                }
            }

        case .switchVPN(let need):
            VStack(spacing: 12) {
                if need == .tunnel {
                    GlassActionButton(title: LocalizedStringKey(LoopbackVPN.actionTitle), systemImage: "power", prominent: true) {
                        LoopbackVPN.turnOn()
                    }
                }
                GlassActionButton(title: "It's On, Continue", systemImage: "arrow.forward", prominent: need == .internet) {
                    controller.vpnSwitched()
                }
                GlassActionButton(title: "Cancel", systemImage: "xmark") { controller.cancel() }
            }

        case .success(let app) where queue.hasNext:
            VStack(spacing: 12) {
                GlassActionButton(title: LocalizedStringKey(String(localized: "Next: \(queue.waiting.first?.name ?? "")")), systemImage: "forward.fill", prominent: true) {
                    queue.skipToNext()
                }
                GlassActionButton(title: "Stop the Queue", systemImage: "stop.fill") { controller.finish() }
                Text(String(localized: "\(app.name) is installed. The next app starts in a moment."))
                    .font(.footnote)
                    .foregroundStyle(Aurora.secondaryText)
                    .multilineTextAlignment(.center)
            }

        case .success(let app):
            VStack(spacing: 12) {
                if !queue.skipped.isEmpty {
                    Text(String(localized: "Not installed, because the download didn't work: \(queue.skipped.map(\.name).joined(separator: ", "))"))
                        .font(.footnote)
                        .foregroundStyle(Aurora.danger)
                        .multilineTextAlignment(.center)
                }
                if app.store?.needsJIT == true {
                    GlassActionButton(title: "Open with JIT", systemImage: "bolt.fill", prominent: true) {
                        jit.start(bundleID: app.bundleID, appName: app.name)
                    }
                    .disabled(jit.isRunning)
                    .opacity(jit.isRunning ? 0.55 : 1)
                }
                if let file = controller.signedIPA {
                    ShareLink(item: file) {
                        Label(String(localized: "Share the Signed IPA"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AltLoadButtonStyle(prominent: false))
                }
                GlassActionButton(title: "Done", systemImage: "checkmark", prominent: app.store?.needsJIT != true, tint: Aurora.success) {
                    controller.finish()
                }
            }
            .alert(jit.finished?.title ?? "", isPresented: Binding(get: { jit.finished != nil }, set: { if !$0 { jit.finished = nil } })) {
                Button("OK", role: .cancel) { jit.finished = nil }
            } message: {
                Text(jit.finished?.message ?? "")
            }

        case .failed(let message):
            VStack(spacing: 12) {
                GlassActionButton(title: "Try Again", systemImage: "arrow.clockwise", prominent: true) {
                    controller.reset()
                }
                if ErrorHelp.matching(message)?.id == "0xe8008021" {
                    GlassActionButton(title: "Make Room", systemImage: "moon.zzz") { makingRoom = true }
                }
                // The checks find what's wrong faster than the steps in the message.
                if Self.isConnectionProblem(message) {
                    GlassActionButton(title: "Fix My Connection", systemImage: "stethoscope") { checkingConnection = true }
                        .sheet(isPresented: $checkingConnection) {
                            NavigationStack {
                                HealthCheckView {
                                    checkingConnection = false
                                    controller.finish()
                                }
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) { CloseButton { checkingConnection = false } }
                                }
                            }
                            .auroraTheme()
                        }
                }
                GlassActionButton(title: logCopied ? "Copied" : "Copy Log",
                                  systemImage: logCopied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.string = AppLog.shared.report(error: message)
                    logCopied = true
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        logCopied = false
                    }
                }
                if queue.hasNext {
                    GlassActionButton(title: "Skip to the Next App", systemImage: "forward.fill") { queue.skipToNext() }
                }
                GlassActionButton(title: "Report a Problem", systemImage: "exclamationmark.bubble") { reporting = true }
                    .problemReport(isPresented: $reporting, error: message)
                GlassActionButton(title: "Close") { controller.finish() }
            }
        }
    }

    private static func isConnectionProblem(_ message: String) -> Bool {
        ["tunnel", "pairing", "VPN", "Developer Mode", "this device", "Connection refused"].contains { message.contains($0) }
    }

    private var phaseKey: String {
        switch controller.phase {
        case .idle: "idle"
        case .checking: "checking"
        case .downloading: "downloading"
        case .needsVPN: "vpn"
        case .switchVPN(let need): "switch-\(need.rawValue)"
        case .working: "working"
        case .success: "success"
        case .failed: "failed"
        }
    }
}
