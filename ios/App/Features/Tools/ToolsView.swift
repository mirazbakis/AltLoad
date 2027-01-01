import SwiftUI

enum ToolRoute: Hashable {
    case altServer, pair, pairingToApps, entitlements, appIDs, certificates, portal, jit, location, deviceApps, otherDevice, crashes, logs, thisDevice, history
}

/// Lets other screens open a tool (e.g. "Go to Pair" from Install).
@MainActor
final class ToolsRouter: ObservableObject {
    static let shared = ToolsRouter()
    @Published var path: [ToolRoute] = []
    private init() {}
}

/// One tab for everything that isn't installing: AltServer, JIT, location,
/// pairing, pairing files for other apps, entitlements and the Apple ID's certificates.
struct ToolsView: View {
    @ObservedObject private var router = ToolsRouter.shared
    @ObservedObject private var altServer = AltServerHost.shared
    @ObservedObject private var pairings = PairingStore.shared
    @ObservedObject private var entitlements = EntitlementSettings.shared
    @ObservedObject private var location = LocationSpoofer.shared
    @ObservedObject private var logs = LiveLogs.shared

    var body: some View {
        NavigationStack(path: $router.path) {
            AuroraScreen {
                section("Apps", [
                    .init(.deviceApps, String(localized: "My Apps")),
                    .init(.jit, String(localized: "JIT")),
                    .init(.otherDevice, String(localized: "Another iPhone")),
                    .init(.location, String(localized: "Location"), active: location.isRunning),
                    .init(.history, String(localized: "History")),
                    .init(.crashes, String(localized: "Crash Reports")),
                ])
                section("Device", [
                    .init(.pair, String(localized: "Pair"), active: pairings.selfPairing != nil),
                    .init(.pairingToApps, String(localized: "Pairing Files")),
                    .init(.altServer, String(localized: "AltServer"), active: altServer.isRunning),
                    .init(.thisDevice, String(localized: "This iPhone")),
                    .init(.logs, String(localized: "Live Logs"), active: logs.running),
                ])
                section("Apple ID", [
                    .init(.portal, String(localized: "Developer Portal")),
                    .init(.entitlements, String(localized: "Entitlements"), active: !entitlements.enabled.isEmpty),
                ])
            }
            .navigationTitle(String(localized: "Tools"))
            .toolbarTitleDisplayMode(.inlineLarge)
            .settingsButton()
            .navigationDestination(for: ToolRoute.self) { route in
                switch route {
                case .altServer: AltServerView()
                case .pair: PairView()
                case .pairingToApps: PairingToAppsView()
                case .entitlements: EntitlementsView()
                case .appIDs: AppIDsView()
                case .certificates: CertificatesView()
                case .portal: DeveloperPortalView()
                case .jit: JITView()
                case .location: LocationView()
                case .deviceApps: DeviceAppsView()
                case .otherDevice: OtherDeviceView()
                case .crashes: CrashReportsView()
                case .logs: LiveLogsView()
                case .thisDevice: ThisDeviceView()
                case .history: InstallHistoryView()
                }
            }
        }
    }

    private struct Tool: Identifiable {
        let route: ToolRoute
        let title: String
        let active: Bool
        var id: ToolRoute { route }

        init(_ route: ToolRoute, _ title: String, active: Bool = false) {
            self.route = route
            self.title = title
            self.active = active
        }
    }

    private func section(_ title: LocalizedStringKey, _ tools: [Tool]) -> some View {
        VStack(spacing: 10) {
            SectionLabel(title: title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(tools) { tile($0) }
            }
        }
    }

    /// Icon and name. A green dot means it's on or set up.
    private func tile(_ tool: Tool) -> some View {
        NavigationLink(value: tool.route) {
            VStack(spacing: 8) {
                ToolLogo(route: tool.route, size: 44)
                Text(tool.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Aurora.frost)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 104)
            .cardSurface(radius: 20)
            .overlay(alignment: .topTrailing) {
                if tool.active {
                    Circle().fill(Aurora.success).frame(width: 8, height: 8).padding(12)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(tool.active ? String(localized: "On") : "")
    }
}
