import SwiftUI

/// Settings › Anisette › Server Status: which servers answer right now, and how fast.
struct AnisetteStatusView: View {
    @ObservedObject private var anisette = AnisetteServers.shared
    @ObservedObject private var install = InstallController.shared
    @State private var times: [String: Duration?] = [:]
    @State private var checking = false

    private var sorted: [AnisetteServer] {
        anisette.servers.enumerated().sorted { a, b in
            let (x, y) = (rank(a.element), rank(b.element))
            return x == y ? a.offset < b.offset : x < y
        }.map(\.element)
    }

    private func rank(_ server: AnisetteServer) -> Duration {
        guard let checked = times[server.address] else { return .seconds(50) }
        return checked ?? .seconds(100)
    }

    var body: some View {
        List {
            Section {
                ForEach(sorted) { server in
                    Button { install.anisetteURL = server.address } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: server.name).foregroundStyle(Aurora.frost)
                                Text(verbatim: URL(string: server.address)?.host() ?? server.address).font(.caption).foregroundStyle(Aurora.secondaryText)
                            }
                            Spacer()
                            status(server)
                            if install.anisetteURL == server.address { Image(systemName: "checkmark").foregroundStyle(Aurora.accent) }
                        }
                    }
                    .accessibilityAddTraits(install.anisetteURL == server.address ? .isSelected : [])
                }
            } footer: {
                Text("Tap a server and AltLoad only signs in through that one. A server that answers can still be refused by Apple. Automatic starts with the one that worked last and goes on to the others.")
            }
            .auroraRow()

            Section {
                Button(String(localized: "Use Automatic")) { install.anisetteURL = AnisetteServers.automatic }
                    .disabled(install.anisetteURL == AnisetteServers.automatic)
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Server Status"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await check() }
        .task { await check() }
    }

    @ViewBuilder
    private func status(_ server: AnisetteServer) -> some View {
        if let checked = times[server.address] {
            if let time = checked {
                Text(time.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow, maximumUnitCount: 1)))
                    .font(.footnote.monospacedDigit()).foregroundStyle(Aurora.success)
            } else {
                Text("No answer").font(.footnote).foregroundStyle(Aurora.danger)
            }
        } else {
            ProgressView()
        }
    }

    private func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        await anisette.refresh()
        times = [:]
        await anisette.measure { server, time in times[server.address] = .some(time) }
    }
}
