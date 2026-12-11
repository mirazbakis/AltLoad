import Combine
import SwiftUI

/// Sets up the loopback VPN: WireGuard from the App Store, the AltLoad tunnel
/// handed to it through the share sheet, then switched on. Optionally a one-action
/// shortcut, so AltLoad can switch it on by itself afterwards.
struct VPNGuideView: View {
    var onConnected: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var active = LoopbackVPN.isActive
    @State private var usesShortcut = LoopbackVPN.usesShortcut
    @State private var keepAnswering = LoopbackVPN.keepAnswering
    @State private var showShortcutSteps = false
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    VStack(alignment: .leading, spacing: 22) {
                        step(1, title: "Get WireGuard", detail: "Free on the App Store.") {
                            Button { openURL(LoopbackVPN.wireGuardAppStoreURL) } label: {
                                Label(String(localized: "App Store"), systemImage: "arrow.down.app")
                            }
                            .buttonStyle(LightPillStyle())
                        }
                        step(2, title: "Add the AltLoad tunnel", detail: "Choose WireGuard, then tap Allow when iOS asks.") {
                            ShareLink(item: LoopbackVPN.configFileURL) {
                                Label(String(localized: "Add to WireGuard"), systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(LightPillStyle())
                        }
                        step(3, title: "Switch it on", detail: "In WireGuard, turn on AltLoad. To keep it on by itself, edit it and turn on On-Demand for Wi-Fi and Cellular.") {
                            EmptyView()
                        }
                    }
                    shortcutSection
                    Toggle(isOn: $keepAnswering) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Work for other apps").font(.body.weight(.semibold))
                            Text("Keeps AltLoad running in the background so SideStore, StikDebug and other apps built for LocalDevVPN can use the tunnel too.")
                                .font(.subheadline)
                                .foregroundStyle(Aurora.secondaryText)
                        }
                    }
                    .onChange(of: keepAnswering) { _, on in LoopbackVPN.keepAnswering = on }
                    .padding(16)
                    .cardSurface(radius: 18)
                    Text("Only \(LoopbackVPN.targetIP) goes through the tunnel. AltLoad answers it on this iPhone, so your browsing and DNS never pass through it and nothing leaves your phone.")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
            }
            .background(AppBackground())
            .navigationTitle("VPN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } }
            }
        }
        .onAppear { LoopbackVPN.startResponder() }
        .onReceive(timer) { _ in
            let now = LoopbackVPN.isActive
            guard now != active else { return }
            withAnimation(.spring(duration: 0.35)) { active = now }
            if now {
                LoopbackVPN.logState()
                // An app asked through localdevvpn://: go back to it, as LocalDevVPN did.
                if let back = VPNGuide.shared.returnTo {
                    VPNGuide.shared.returnTo = nil
                    LoopbackVPN.returnAfterAMoment(to: back)
                    dismiss()
                }
                if let onConnected {
                    onConnected()
                    dismiss()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: active ? "checkmark.circle" : "network")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(active ? Aurora.success : Aurora.sky)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(active ? String(localized: "Connected") : String(localized: "Not connected"))
                    .font(.title3.weight(.semibold))
                Text("AltLoad reaches this iPhone through a WireGuard tunnel it answers itself.")
                    .font(.subheadline)
                    .foregroundStyle(Aurora.secondaryText)
            }
        }
        .padding(.top, 8)
    }

    private func step<Accessory: View>(_ number: Int, title: LocalizedStringKey, detail: LocalizedStringKey,
                                       @ViewBuilder accessory: () -> Accessory) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Aurora.frost.opacity(0.9))
                .frame(width: 26, height: 26)
                .overlay { Circle().strokeBorder(Aurora.frost.opacity(0.25), lineWidth: 1) }
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(Aurora.secondaryText)
                accessory()
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Optional shortcut

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $usesShortcut) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let AltLoad switch it on").font(.body.weight(.semibold))
                    Text("Needs a one-action shortcut. iOS doesn't let one app switch on another app's VPN any other way.")
                        .font(.subheadline)
                        .foregroundStyle(Aurora.secondaryText)
                }
            }
            .onChange(of: usesShortcut) { _, on in
                LoopbackVPN.usesShortcut = on
                if on { showShortcutSteps = true }
            }
            DisclosureGroup(isExpanded: $showShortcutSteps) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open Shortcuts and tap +.")
                    Text("2. Add the Set VPN action.")
                    Text("3. Set it to Connect, and pick AltLoad.")
                    Text("4. Name the shortcut \(LoopbackVPN.shortcutName).")
                }
                .font(.subheadline)
                .foregroundStyle(Aurora.secondaryText)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text("How to make it").font(.subheadline.weight(.medium))
            }
        }
        .padding(16)
        .cardSurface(radius: 18)
    }
}

/// A light, outlined pill for small actions inside a screen.
struct LightPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .foregroundStyle(Aurora.frost)
            .background(Aurora.frost.opacity(configuration.isPressed ? 0.14 : 0.07), in: .capsule)
            .overlay { Capsule().strokeBorder(Aurora.frost.opacity(0.16), lineWidth: 1) }
            .contentShape(.capsule)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

#Preview {
    VPNGuideView().auroraTheme()
}
