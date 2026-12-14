import SwiftUI

/// Settings › Fix My Connection: every check with what's wrong, and one button for the
/// first problem. Checks again when the user comes back from WireGuard or iOS Settings.
struct HealthCheckView: View {
    /// Closes Settings, for a fix that's in Tools.
    let close: () -> Void

    @ObservedObject private var health = HealthCheck.shared
    @ObservedObject private var install = InstallController.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showGuide = false
    @State private var showSignIn = false
    @State private var wentAway = false
    @State private var message: String?

    var body: some View {
        List {
            Section {
                summary
            }
            .auroraRow()

            Section {
                ForEach(HealthCheck.Item.allCases) { item in
                    row(item)
                }
            } footer: {
                Text("Checks in the order an install needs them, so start with the first problem.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Fix My Connection"))
        .navigationBarTitleDisplayMode(.inline)
        .task { if !install.isBusy { await health.run() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wentAway = true }
            if phase == .active, wentAway {
                wentAway = false
                if health.problems > 0, !showGuide, !showSignIn, !install.isBusy { check() }
            }
        }
        .sheet(isPresented: $showGuide, onDismiss: check) {
            VPNGuideView().auroraTheme()
        }
        .fullScreenCover(isPresented: $showSignIn, onDismiss: check) {
            SignInSheet(anisetteURL: install.anisetteURL) { credentials, remember in
                CertificatesController.shared.load(with: credentials, remember: remember)
            }
            .auroraTheme()
        }
    }

    // MARK: - Summary

    private var summary: some View {
        VStack(spacing: 14) {
            Image(systemName: health.running ? "stethoscope" : health.problems == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 44))
                .foregroundStyle(health.running ? Aurora.sky : health.problems == 0 ? Aurora.success : Aurora.ember)
                .symbolEffect(.pulse, isActive: health.running)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Aurora.secondaryText)
                    .multilineTextAlignment(.center)
            }
            if let problem = health.firstProblem, let fix = health.fixes[problem], !health.running {
                Button { perform(fix) } label: {
                    Label(Self.title(of: fix), systemImage: "wrench.and.screwdriver").frame(maxWidth: .infinity)
                }
                .buttonStyle(AltLoadButtonStyle())
            }
            Button(action: check) {
                Label(health.running ? String(localized: "Checking…") : String(localized: "Check Again"), systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(AltLoadButtonStyle(prominent: false))
            .disabled(health.running || install.isBusy)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }

    private var title: String {
        if health.running { return String(localized: "Checking your connection…") }
        if health.lastRun == nil { return String(localized: "Not checked yet") }
        switch health.problems {
        case 0: return String(localized: "Everything works")
        case 1: return String(localized: "1 thing needs fixing")
        default: return String(localized: "\(health.problems) things need fixing")
        }
    }

    // MARK: - Rows

    private func row(_ item: HealthCheck.Item) -> some View {
        let state = health.states[item] ?? .waiting
        return HStack(alignment: .top, spacing: 14) {
            SettingsIcon(Self.icon(of: item), symbol: Self.symbol(of: item), color: Self.color(of: item))
            VStack(alignment: .leading, spacing: 3) {
                Text(Self.name(of: item))
                if let detail = detail(state) {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let fix = health.fixes[item], item != health.firstProblem, !health.running {
                    Button(Self.title(of: fix)) { perform(fix) }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            mark(state).frame(width: 24, height: 30)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func detail(_ state: HealthCheck.State) -> String? {
        switch state {
        case .note(let text), .bad(let text): text
        case .skipped: String(localized: "Fix the problem above first.")
        default: nil
        }
    }

    @ViewBuilder
    private func mark(_ state: HealthCheck.State) -> some View {
        switch state {
        case .waiting: Image(systemName: "circle.dotted").foregroundStyle(Aurora.secondaryText).accessibilityHidden(true)
        case .checking: ProgressView()
        case .good: Image(systemName: "checkmark.circle.fill").foregroundStyle(Aurora.success).accessibilityLabel(String(localized: "Works"))
        case .note: Image(systemName: "info.circle.fill").foregroundStyle(Aurora.sky).accessibilityHidden(true)
        case .bad: Image(systemName: "xmark.circle.fill").foregroundStyle(Aurora.danger).accessibilityLabel(String(localized: "Needs fixing"))
        case .skipped: Image(systemName: "minus.circle").foregroundStyle(Aurora.secondaryText).accessibilityHidden(true)
        }
    }

    private static func name(of item: HealthCheck.Item) -> String {
        switch item {
        case .internet: String(localized: "Internet")
        case .vpn: String(localized: "VPN")
        case .loopback: String(localized: "Tunnel answers")
        case .pairing: String(localized: "Pairing")
        case .iPhone: String(localized: "This iPhone")
        case .developerMode: String(localized: "Developer Mode")
        case .appleID: String(localized: "Apple ID")
        case .anisette: String(localized: "Anisette")
        }
    }

    private static func icon(of item: HealthCheck.Item) -> String {
        switch item {
        case .internet: "wifi"
        case .vpn: "vpn"
        case .loopback: "local-network"
        case .pairing: "paired-devices"
        case .iPhone: "iphone-on-iphone"
        case .developerMode: "developer-tools"
        case .appleID: "account"
        case .anisette: "secure-element"
        }
    }

    private static func symbol(of item: HealthCheck.Item) -> String {
        switch item {
        case .internet: "wifi"
        case .vpn: "network.badge.shield.half.filled"
        case .loopback: "arrow.triangle.2.circlepath"
        case .pairing: "link"
        case .iPhone: "iphone"
        case .developerMode: "hammer.fill"
        case .appleID: "person.fill"
        case .anisette: "server.rack"
        }
    }

    private static func color(of item: HealthCheck.Item) -> Color {
        switch item {
        case .internet, .vpn: .blue
        case .loopback: .teal
        case .pairing: .green
        case .iPhone, .developerMode: .gray
        case .appleID: .indigo
        case .anisette: .purple
        }
    }

    // MARK: - Fixing

    private static func title(of fix: HealthCheck.Fix) -> String {
        switch fix {
        case .turnOnVPN: String(localized: "Turn On VPN")
        case .pair: String(localized: "Pair This iPhone")
        case .showDeveloperMode: String(localized: "Show in iOS Settings")
        case .signIn: String(localized: "Sign In")
        case .automaticAnisette: String(localized: "Use Automatic")
        }
    }

    private func check() {
        message = nil
        Task { await health.run() }
    }

    private func perform(_ fix: HealthCheck.Fix) {
        switch fix {
        case .turnOnVPN:
            // The guide can't open behind Settings, so it opens from here.
            if LoopbackVPN.usesShortcut { LoopbackVPN.turnOn() } else { showGuide = true }
        case .pair:
            close()
            ShortcutRouter.shared.tab = .tools
            ToolsRouter.shared.path = [.pair]
        case .showDeveloperMode:
            Task {
                do {
                    try await DeviceOps.developerMode(.reveal)
                    message = String(localized: "Open iOS Settings › Privacy & Security › Developer Mode and turn it on.")
                } catch {
                    message = error.localizedDescription
                }
            }
        case .signIn:
            showSignIn = true
        case .automaticAnisette:
            install.anisetteURL = AnisetteServers.automatic
            check()
        }
    }
}
