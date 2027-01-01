import SwiftUI

/// About AltLoad: version, the people whose work it builds on, and the legal links.
/// Settings live behind the gear at the top right.
struct AboutView: View {
    @ObservedObject private var install = InstallController.shared
    @ObservedObject private var altServer = AltServerHost.shared
    @ObservedObject private var entitlements = EntitlementSettings.shared
    @State private var reporting = false

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "–"
        let pre = Bundle.main.infoDictionary?["AltLoadPrerelease"] as? String ?? ""
        return pre.isEmpty ? "\(v) (\(b))" : "\(v) \(pre) (\(b))"
    }

    var body: some View {
        NavigationStack {
            AuroraScreen {
                hero

                HStack(spacing: 8) {
                    StatTile(title: "Apps", value: "\(install.apps.count)")
                    StatTile(title: "Entitlements", value: "\(entitlements.enabled.count)")
                    StatTile(title: "AltServer", value: altServer.isRunning ? "On" : "Off")
                }

                Link(destination: URL(string: "https://discord.gg/KZQFCpcrss")!) {
                    HStack(spacing: 14) {
                        IconTile(symbol: "bubble.left.and.bubble.right.fill", tint: Color(red: 0.35, green: 0.40, blue: 0.95), size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "Discord").font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
                            Text("Get help, share ideas and hear about new versions").font(.caption).foregroundStyle(Aurora.secondaryText)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right").flipsForRightToLeftLayoutDirection(true)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Aurora.secondaryText)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 64)
                    .contentShape(.rect)
                    .cardSurface()
                }
                .buttonStyle(.plain)

                NavigationLink {
                    AuroraScreen { thanksList }
                        .navigationTitle(String(localized: "Special Thanks"))
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    HStack(spacing: 14) {
                        IconTile(symbol: "heart.fill", tint: Color(red: 0.93, green: 0.40, blue: 0.50), size: 36)
                        Text("Special Thanks").font(.subheadline.weight(.medium)).foregroundStyle(Aurora.frost)
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Aurora.secondaryText)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                    .cardSurface()
                }
                .buttonStyle(.plain)

                VStack(spacing: 10) {
                    SectionLabel(title: "Legal")
                    VStack(spacing: 0) {
                        link(String(localized: "Terms of Service"), symbol: "doc.text", url: "https://mirazbakis.com/terms.html")
                        divider
                        link(String(localized: "AltLoad License"), symbol: "checkmark.seal", url: "https://github.com/mirazbakis/AltLoad/blob/main/LICENSE.md")
                        divider
                        link(String(localized: "Third-Party Notices"), symbol: "list.bullet", url: "https://github.com/mirazbakis/AltLoad/blob/main/THIRD_PARTY_NOTICES.md")
                        divider
                        link(String(localized: "Security Policy"), symbol: "lock.shield", url: "https://github.com/mirazbakis/AltLoad/blob/main/SECURITY.md")
                    }
                    .cardSurface()
                }

                VStack(spacing: 10) {
                    SectionLabel(title: "Project")
                    VStack(spacing: 0) {
                        NavigationLink {
                            ReleaseNotesView()
                        } label: {
                            HStack(spacing: 14) {
                                IconTile(symbol: "sparkles", tint: Aurora.mist, size: 36)
                                Text("Release Notes").font(.subheadline.weight(.medium)).foregroundStyle(Aurora.frost)
                                Spacer()
                                Image(systemName: "chevron.forward").font(.caption.weight(.bold)).foregroundStyle(Aurora.secondaryText)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 56)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        divider
                        link(String(localized: "Website"), symbol: "globe", url: "https://altload.org/")
                        divider
                        link(String(localized: "Source Code"), symbol: "chevron.left.forwardslash.chevron.right", url: "https://github.com/mirazbakis/AltLoad")
                        divider
                        Button { reporting = true } label: {
                            HStack(spacing: 14) {
                                IconTile(symbol: "exclamationmark.bubble", tint: Aurora.mist, size: 36)
                                Text("Report a Problem").font(.subheadline.weight(.medium)).foregroundStyle(Aurora.frost)
                                Spacer()
                                Image(systemName: "arrow.up.right").flipsForRightToLeftLayoutDirection(true).font(.caption.weight(.bold)).foregroundStyle(Aurora.secondaryText)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 56)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .problemReport(isPresented: $reporting)
                    }
                    .cardSurface()
                }

                Text("AltLoad isn't affiliated with AltStore, SideStore, LiveContainer, Husk, UTM, MeloNX, Madeira, Riley Testut or Apple. Apple, iPhone and iOS are trademarks of Apple Inc.")
                    .font(.caption)
                    .foregroundStyle(Aurora.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }
            .navigationTitle(String(localized: "About"))
            .toolbarTitleDisplayMode(.inlineLarge)
            .settingsButton()
        }
    }

    private var hero: some View {
        VStack(spacing: 14) {
            AltLoadMark(size: 104)
            VStack(spacing: 4) {
                Text("AltLoad")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Aurora.frost)
                Text("Version \(version)")
                    .font(.subheadline)
                    .foregroundStyle(Aurora.secondaryText)
                Text("AltLoad by Miraz Bakis")
                    .font(.caption)
                    .foregroundStyle(Aurora.secondaryText)
            }
            Text("Stores, emulators and your own apps, signed and installed on this iPhone. No computer.")
                .font(.subheadline)
                .foregroundStyle(Aurora.mist)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var divider: some View {
        Rectangle()
            .fill(Aurora.hairline)
            .frame(height: 1)
            .padding(.leading, 66)
    }

    private func credit(_ name: String, work: String, symbol: String, tint: Color, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 14) {
                IconTile(symbol: symbol, tint: tint, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Aurora.frost)
                    Text(work).font(.caption).foregroundStyle(Aurora.secondaryText)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").flipsForRightToLeftLayoutDirection(true)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Aurora.secondaryText)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 64)
            .contentShape(.rect)
        }
    }

    /// Everyone AltLoad builds on, on its own screen.
    private var thanksList: some View {
                    VStack(spacing: 0) {
            credit("jkcoxson", work: String(localized: "idevice: the link from this iPhone to itself"),
                   symbol: "cable.connector", tint: Aurora.accentDeep, url: "https://github.com/jkcoxson")
            divider
            credit("nab138", work: String(localized: "isideload: Apple ID sign-in and code signing"),
                   symbol: "signature", tint: Aurora.forest, url: "https://github.com/nab138/isideload")
            divider
            credit("StephenDev0", work: String(localized: "StikPair and StikDebug: pairing and JIT"),
                   symbol: "antenna.radiowaves.left.and.right", tint: Color(red: 0.42, green: 0.30, blue: 0.70), url: "https://github.com/StephenDev0")
            divider
            credit(String(localized: "Riley Testut"), work: String(localized: "AltStore and the AltServer protocol"),
                   symbol: "square.stack.3d.up.fill", tint: Color(red: 0.02, green: 0.48, blue: 0.48), url: "https://github.com/altstoreio/AltStore")
            divider
            credit(String(localized: "SideStore Team"), work: String(localized: "SideStore and the public anisette servers"),
                   symbol: "arrow.triangle.2.circlepath", tint: Color(red: 0.55, green: 0.30, blue: 0.62), url: "https://github.com/SideStore")
            divider
            credit(String(localized: "LiveContainer"), work: String(localized: "Running apps without installing them"),
                   symbol: "shippingbox.fill", tint: Color(red: 0.70, green: 0.42, blue: 0.16), url: "https://github.com/LiveContainer/LiveContainer")
            divider
            credit("Leviidev", work: String(localized: "Husk: Android apps and games on your iPhone"),
                   symbol: "gamecontroller.fill", tint: Aurora.accentDeep, url: "https://github.com/Leviidev/Husk")
            divider
            credit("UTM", work: String(localized: "Run Windows, Linux and more in virtual machines"),
                   symbol: "desktopcomputer", tint: Aurora.accentDeep, url: "https://github.com/utmapp/UTM")
            divider
            credit("MeloNX", work: String(localized: "Nintendo Switch emulator"),
                   symbol: "gamecontroller.fill", tint: Aurora.accentDeep, url: "https://starforgejo.dev/projects/MeloNX")
            divider
            credit("willfaust", work: String(localized: "Madeira: Windows PC games on your iPhone"),
                   symbol: "pc", tint: Aurora.accentDeep, url: "https://github.com/willfaust/Madeira")
            divider
            credit("doronz88", work: String(localized: "Developer Disk Images for JIT and location"),
                   symbol: "opticaldisc", tint: Aurora.accentDeep, url: "https://github.com/doronz88/DeveloperDiskImage")
        }
        .cardSurface()
    }

    private func link(_ title: String, symbol: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 14) {
                IconTile(symbol: symbol, tint: Aurora.mist, size: 36)
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Aurora.frost)
                Spacer()
                Image(systemName: "arrow.up.right").flipsForRightToLeftLayoutDirection(true)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Aurora.secondaryText)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
    }
}
