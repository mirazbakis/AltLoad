import SwiftUI

/// The Airplane Mode steps, over whatever needs the tunnel.
struct MobileDataSheet: View {
    @ObservedObject private var link = MobileDataLink.shared

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 22) {
                Spacer()
                Image(systemName: symbol)
                    .font(.system(size: 64, weight: .semibold))
                    .foregroundStyle(Aurora.accent)
                    .contentTransition(.symbolEffect(.replace))
                Text(title)
                    .font(.title.bold())
                    .foregroundStyle(Aurora.frost)
                    .multilineTextAlignment(.center)
                Text(detail)
                    .font(.body)
                    .foregroundStyle(Aurora.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if link.step == .turnOn && link.vpnOff {
                    Label(String(localized: "The VPN is off"), systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Aurora.ember)
                    GlassActionButton(title: LocalizedStringKey(LoopbackVPN.actionTitle), systemImage: "power") { LoopbackVPN.turnOn() }
                }
                ProgressView()
                Spacer()
                if link.step != .connecting {
                    GlassActionButton(title: "I've Done This", prominent: true) { link.goOn() }
                }
                Button(String(localized: "Cancel")) { link.cancel() }
                    .foregroundStyle(Aurora.secondaryText)
                    .frame(minHeight: 44)
            }
            .frame(maxWidth: 480)
            .padding(24)
        }
        .animation(.spring(duration: 0.4), value: link.step)
        .interactiveDismissDisabled()
    }

    private var symbol: String {
        switch link.step {
        case .turnOn, nil: "airplane"
        case .connecting: "link"
        case .turnOff: "antenna.radiowaves.left.and.right"
        }
    }

    private var title: String {
        if MobileDataLink.method == .shortcuts {
            switch link.step {
            case .turnOn, nil: return String(localized: "Turning mobile data off")
            case .turnOff: return String(localized: "Turning mobile data on")
            default: break
            }
        }
        return switch link.step {
        case .turnOn, nil: String(localized: "Turn on Airplane Mode")
        case .connecting: String(localized: "Connecting…")
        case .turnOff: String(localized: "Turn off Airplane Mode")
        }
    }

    private var detail: String {
        if MobileDataLink.method == .shortcuts, link.step != .connecting {
            return String(localized: "Your shortcut does this. If it didn't run, switch mobile data in Control Center yourself. Leave the VPN connected.")
        }
        return switch link.step {
        case .turnOn, nil: String(localized: "You're on mobile data, where iOS only lets AltLoad connect in Airplane Mode. Open Control Center, turn it on, and leave the VPN connected.")
        case .connecting: MobileDataLink.method == .shortcuts ? String(localized: "This takes a moment.") : String(localized: "Keep Airplane Mode on.")
        case .turnOff: String(localized: "AltLoad is connected. Turn mobile data back on to go on. Leave the VPN connected.")
        }
    }
}
