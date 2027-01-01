import SwiftUI

/// A tool's icon: a standalone symbol in AltLoad's blue, or the real app icon where the
/// tool belongs to an app (AltLoad's own apps, AltStore's AltServer).
struct ToolLogo: View {
    let route: ToolRoute
    var size: CGFloat = 44
    @ObservedObject private var install = InstallController.shared

    var body: some View {
        Group {
            switch route {
            case .deviceApps: AltLoadMark(size: size)
            case .altServer: altStoreIcon
            case .jit: symbol("bolt.fill")
            case .otherDevice: symbol("iphone.gen3.radiowaves.left.and.right")
            case .location: symbol("location.fill")
            case .pair: symbol("antenna.radiowaves.left.and.right")
            case .pairingToApps: symbol("doc.badge.gearshape.fill")
            case .certificates: symbol("signature")
            case .portal: symbol("person.badge.key.fill")
            case .appIDs: symbol("tag.fill")
            case .crashes: symbol("waveform.path.ecg")
            case .logs: symbol("text.alignleft")
            case .thisDevice: symbol("iphone.gen3")
            case .history: symbol("clock.arrow.circlepath")
            case .entitlements: symbol("checkmark.shield.fill")
            }
        }
        .frame(height: size)
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: size * 0.7, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(LinearGradient(colors: [Aurora.sky, Aurora.accent], startPoint: .top, endPoint: .bottom))
    }

    /// AltStore's icon from its source; the symbol until it loads or when offline.
    private var altStoreIcon: some View {
        AsyncImage(url: install.releases[.altstore]?.iconURL) { image in
            image.resizable().scaledToFit()
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
        } placeholder: {
            symbol("server.rack")
        }
    }
}
