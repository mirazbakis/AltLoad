import SwiftUI

@main
struct AltLoadApp: App {
    @UIApplicationDelegateAdaptor(AltLoadAppDelegate.self) private var appDelegate

    init() {
        AppLog.shared.info(.app, "Launched: \(AppLog.deviceSummary)")
        AppleIDStore.restoreLostAccounts()
        AppleIDStore.allowPasswordsWhileLocked()
        ClientConfig.saved.use()
        SelfHandover.take()
        AppleIDStore.takeHandedOverSignIn()
        InstallController.shared.adoptSelf()
        InstallController.shared.updateWidgets()
        PairingController.shared.registerBackgroundTask()
        AutoRefresh.shared.registerBackgroundTask()
        // AltLoad's end of the WireGuard tunnel, so the VPN works whenever AltLoad runs.
        LoopbackVPN.startResponder()
        // Be ready as soon as AltStore looks for an AltServer.
        AltServerHost.shared.startIfEnabled()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .auroraTheme()
        }
    }
}

enum AppTab: Hashable {
    case install, tools, about
}

struct RootView: View {
    @State private var tab: AppTab = .install
    @StateObject private var install = InstallController.shared
    @StateObject private var updates = UpdateChecker.shared
    @StateObject private var jit = JITCenter.shared
    @ObservedObject private var mobileData = MobileDataLink.shared
    @ObservedObject private var shortcuts = ShortcutRouter.shared
    @ObservedObject private var handoff = CertificateHandoff.shared
    @ObservedObject private var sourceLink = SourceLink.shared
    @ObservedObject private var vpnGuide = VPNGuide.shared
    @ObservedObject private var linkImport = LinkImport.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("welcome.seen") private var welcomeSeen = false
    /// Past the welcome screen and into the first steps; `welcomeSeen` comes after those.
    @AppStorage("onboarding.started") private var onboarding = false

    var body: some View {
        if welcomeSeen {
            tabs
        } else if onboarding {
            OnboardingView {
                tab = .install
                withAnimation(.easeInOut(duration: 0.35)) { welcomeSeen = true }
            }
            .transition(.opacity)
        } else {
            WelcomeView {
                withAnimation(.easeInOut(duration: 0.35)) { onboarding = true }
            }
            .transition(.opacity)
        }
    }

    private var tabs: some View {
        tabView
        .minimizingTabBarOnScroll()
        // Installs and refreshes run full screen over whichever tab started them.
        .fullScreenCover(item: $install.flow) { target in
            InstallFlowView(target: target) { RootView.openPair(tab: $tab) }
                .auroraTheme()
        }
        .background {
            Color.clear
                .sheet(isPresented: Binding(get: { vpnGuide.isPresented && install.flow == nil },
                                            set: { vpnGuide.isPresented = $0 })) {
                    VPNGuideView().auroraTheme()
                }
        }
        .background {
            Color.clear
                .sheet(isPresented: Binding(get: { mobileData.step != nil && install.flow == nil }, set: { _ in })) {
                    MobileDataSheet().auroraTheme()
                }
        }
        .onOpenURL { url in
            // An IPA or a pairing file, shared to AltLoad.
            if url.isFileURL {
                guard let ipa = linkImport.open(url) else { return }
                tab = .install
                if PairingStore.shared.selfPairing == nil {
                    linkImport.result = String(localized: "Pair this iPhone first.")
                } else {
                    install.begin(.ipa(ipa))
                }
                return
            }
            // Apps built for LocalDevVPN ask through its link; AltLoad answers it now.
            if url.scheme == "localdevvpn" {
                LoopbackVPN.handleLocalDevVPNLink(url)
                return
            }
            // altload:// or stikjit://enable-jit asks for a JIT session; AltLoad confirms first.
            if jit.handle(url: url) { return }
            guard url.scheme == "altload" else { return }
            // SideStore's certificate, when AltLoad asked for it.
            if handoff.handle(url) { return }
            // A pairing file or a certificate, confirmed first.
            if linkImport.handle(url) { return }
            // altload://source?url=…, refresh, pair, jit, location, certificates.
            if AppLinks.open(url, tab: $tab) { return }
            // altload://install?url=https://…/App.ipa: shown for review before anything downloads.
            if url.host() == "install", let link = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "url" })?.value {
                tab = .install
                InstallLink.shared.text = link
                InstallLink.shared.isPresented = true
                return
            }
            // altload://vpn-on (the AltLoad VPN shortcut) or vpn-shortcut-missing.
            if LoopbackVPN.handle(url) {
                install.resumeWhenVPNReady()
                return
            }
            // LocalDevVPN returns here via altload:// after switching the VPN on.
            install.resumeWhenVPNReady()
        }
        // Each alert sits on its own view so they don't replace one another.
        .background {
            Color.clear
                .alert(String(localized: "Enable JIT?"), isPresented: Binding(
                    get: { jit.linkRequest != nil && install.flow == nil },
                    set: { if !$0 { jit.linkRequest = nil } }
                ), presenting: jit.linkRequest) { request in
                    Button(request.scriptSource == nil ? String(localized: "Enable JIT") : String(localized: "Enable and Run Script")) {
                        jit.allow(request)
                    }
                    Button(String(localized: "Cancel"), role: .cancel) { jit.linkRequest = nil }
                } message: { request in
                    if request.scriptSource != nil {
                        Text("A link asks AltLoad to open \(request.target) with JIT and run a script it carries in AltLoad's debugger. Only allow this from apps you trust.")
                    } else {
                        Text("A link asks AltLoad to open \(request.target) with JIT.")
                    }
                }
        }
        .background {
            Color.clear
                .alert(jit.finished?.title ?? "", isPresented: Binding(
                    get: { jit.finished != nil && install.flow == nil },
                    set: { if !$0 { jit.finished = nil } }
                )) {
                    Button("OK", role: .cancel) { jit.finished = nil }
                } message: {
                    Text(jit.finished?.message ?? "")
                }
        }
        .background {
            Color.clear
                .alert(String(localized: "Certificate"), isPresented: Binding(
                    get: { handoff.message != nil && install.flow == nil },
                    set: { if !$0 { handoff.message = nil } }
                )) {
                    Button("OK", role: .cancel) { handoff.message = nil }
                } message: {
                    Text(handoff.message ?? "")
                }
        }
        .background {
            Color.clear
                .alert(String(localized: "Add this source?"), isPresented: Binding(
                    get: { sourceLink.pending != nil && install.flow == nil },
                    set: { if !$0 { sourceLink.pending = nil } }
                ), presenting: sourceLink.pending) { source in
                    Button(String(localized: "Add Source")) { sourceLink.add(source) }
                    Button(String(localized: "Cancel"), role: .cancel) { sourceLink.pending = nil }
                } message: { source in
                    Text(source)
                }
        }
        .background {
            Color.clear
                .alert(sourceLink.result ?? "", isPresented: Binding(
                    get: { sourceLink.result != nil },
                    set: { if !$0 { sourceLink.result = nil } }
                )) {
                    Button("OK", role: .cancel) { sourceLink.result = nil }
                }
        }
        .background {
            Color.clear
                .alert(linkImportTitle, isPresented: Binding(
                    get: { linkImport.pending != nil && install.flow == nil },
                    set: { if !$0 { linkImport.pending = nil } }
                ), presenting: linkImport.pending) { item in
                    Button(String(localized: "Add")) { linkImport.accept(item) }
                    Button(String(localized: "Cancel"), role: .cancel) { linkImport.pending = nil }
                } message: { item in
                    switch item {
                    case .pairing: Text("Another app sent a pairing file. AltLoad will use it to install apps on this iPhone. Only add it if you just asked for it.")
                    case .certificate: Text("A link sent a certificate to sign custom IPAs with. Only add one you know.")
                    }
                }
        }
        .background {
            Color.clear
                .alert(linkImport.result ?? "", isPresented: Binding(
                    get: { linkImport.result != nil },
                    set: { if !$0 { linkImport.result = nil } }
                )) {
                    Button("OK", role: .cancel) { linkImport.result = nil }
                }
        }
        .onChange(of: shortcuts.tab, initial: true) { _, wanted in
            guard let wanted else { return }
            tab = wanted
            shortcuts.tab = nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // iOS can take a suspended app's socket away; this brings it back.
                AppleIDStore.allowPasswordsWhileLocked()
                LoopbackVPN.startResponder()
                LoopbackVPN.logState()
                JITFavorites.shared.updateQuickActions()
                AltServerHost.shared.refresh()
                install.fillInOwnAppleID()
                // The days left are counted when the list is drawn.
                install.objectWillChange.send()
                AutoRefresh.shared.checkIfDue()
                Task { await updates.check() }
            } else if phase == .background {
                LoopbackVPN.releaseIfIdle()
            }
        }
        .task { await updates.check() }
        .fullScreenCover(isPresented: Binding(
            get: { updates.betaEnded != nil && install.flow == nil },
            set: { _ in }
        )) {
            BetaThanksView(version: updates.betaEnded ?? "") { getIt in
                updates.dismissBetaThanks()
                if getIt { openURL(UpdateChecker.installPage) }
            }
        }
        // Waits until an install isn't covering the screen.
        .alert("Update available", isPresented: Binding(
            get: { updates.available != nil && install.flow == nil },
            set: { _ in }
        )) {
            Button("Get Update") { getUpdate(rebuilt: false) }
            Button("Later", role: .cancel) { updates.dismiss() }
        } message: {
            Text("AltLoad \(updates.available ?? "") is available. You have \(updates.currentVersion).")
        }
        .alert("This release was updated since your last install", isPresented: Binding(
            get: { updates.rebuilt != nil && updates.available == nil && install.flow == nil },
            set: { _ in }
        )) {
            Button("Get Update") { getUpdate(rebuilt: true) }
            Button("Later", role: .cancel) { updates.dismiss() }
        } message: {
            Text("AltLoad \(updates.currentVersion) has new fixes under the same version number. Install it again to get them.")
        }
    }

    /// `Tab` came with iOS 18, so iOS 17 gets the same tabs the older way.
    @ViewBuilder
    private var tabView: some View {
        if #available(iOS 18, *) {
            TabView(selection: $tab) {
                Tab(String(localized: "Install"), systemImage: "tray.and.arrow.down.fill", value: AppTab.install) {
                    InstallView(selectedTab: $tab)
                }
                Tab(String(localized: "Tools"), systemImage: "wrench.and.screwdriver.fill", value: AppTab.tools) {
                    ToolsView()
                }
                .badge(expiringSoon)
                Tab(String(localized: "About"), systemImage: "info", value: AppTab.about) {
                    AboutView()
                }
            }
        } else {
            TabView(selection: $tab) {
                InstallView(selectedTab: $tab)
                    .tabItem { Label(String(localized: "Install"), systemImage: "tray.and.arrow.down.fill") }
                    .tag(AppTab.install)
                ToolsView()
                    .tabItem { Label(String(localized: "Tools"), systemImage: "wrench.and.screwdriver.fill") }
                    .badge(expiringSoon)
                    .tag(AppTab.tools)
                AboutView()
                    .tabItem { Label(String(localized: "About"), systemImage: "info") }
                    .tag(AppTab.about)
            }
        }
    }

    /// Apps that expire within a day (or already have), shown on the Tools tab.
    private var expiringSoon: Int {
        install.apps.filter { $0.isExpired || ($0.daysLeft ?? 99) < 1 }.count
    }

    private var linkImportTitle: String {
        if case .certificate? = linkImport.pending { return String(localized: "Add this certificate?") }
        return String(localized: "Use this pairing file?")
    }

    /// AltLoad updates itself when an Apple ID signed it. The other copies come from the site.
    private func getUpdate(rebuilt: Bool) {
        updates.dismiss()
        guard SelfApp.current != nil, PairingStore.shared.selfPairing != nil, !install.isBusy else {
            openURL(UpdateChecker.downloadPage)
            return
        }
        if rebuilt { StoreCatalog.forget(.altload) }
        tab = .install
        install.begin(.store(.altload), reinstall: true)
    }

    /// Switches to Tools and opens Pair.
    static func openPair(tab: Binding<AppTab>) {
        tab.wrappedValue = .tools
        ToolsRouter.shared.path = [.pair]
    }
}

private extension View {
    /// Tucks the tab bar away while scrolling down, on iOS 26 and later.
    @ViewBuilder
    func minimizingTabBarOnScroll() -> some View {
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}
