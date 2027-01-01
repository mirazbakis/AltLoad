import SwiftUI

/// Tools › Apps on This iPhone: every sideloaded app, when it stops opening, and who
/// keeps it signed.
struct DeviceAppsView: View {
    @ObservedObject private var pairings = PairingStore.shared
    @ObservedObject private var controller = InstallController.shared
    @State private var apps: [DeviceOps.DeviceApp] = []
    @State private var loading = false
    @State private var loadError: String?
    @State private var deleting: DeviceOps.DeviceApp?

    var body: some View {
        AuroraScreen {
            if loading && apps.isEmpty {
                GlassCard {
                    HStack(spacing: 14) {
                        ProgressView()
                        Text("Reading installed apps…").font(.subheadline)
                    }
                }
            } else if let loadError {
                GlassCard(tint: Aurora.danger) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(String(localized: "Couldn't read the apps"), systemImage: "exclamationmark.triangle.fill")
                            .font(.headline)
                        Text(loadError)
                            .font(.footnote)
                            .foregroundStyle(Aurora.secondaryText)
                            .textSelection(.enabled)
                    }
                }
            } else if apps.isEmpty {
                GlassCard {
                    Text("No sideloaded apps on this iPhone yet.")
                        .font(.subheadline)
                        .foregroundStyle(Aurora.secondaryText)
                }
            }

            if !apps.isEmpty {
                VStack(spacing: 10) {
                    SectionLabel(title: "Sideloaded apps", trailing: "\(apps.count)")
                    ForEach(apps) { app in
                        row(app).contextMenu {
                            Button(String(localized: "Copy Bundle ID"), systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = app.bundleID
                            }
                            if app.bundleID != Bundle.main.bundleIdentifier {
                                Button(String(localized: "Delete App"), systemImage: "trash", role: .destructive) { deleting = app }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(String(localized: "Apps on This iPhone"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if loading {
                    ProgressView()
                } else {
                    Button { Task { await load() } } label: {
                        Label(String(localized: "Reload"), systemImage: "arrow.clockwise")
                    }
                }
            }
        }
        .task { if apps.isEmpty { await load() } }
        .confirmationDialog(
            String(localized: "Delete this app?"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { app in
            Button(String(localized: "Delete \(app.name)"), role: .destructive) { delete(app) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: { _ in
            Text("The app and its data are removed from this iPhone. This can't be undone.")
        }
    }

    private func row(_ app: DeviceOps.DeviceApp) -> some View {
        let tracked = controller.apps.first { $0.bundleID == app.bundleID }
        return AppBannerRow(
            name: app.name,
            detail: detail(app, tracked: tracked != nil),
            detailColor: app.expires.map { $0 < .now } == true ? Aurora.danger : Aurora.secondaryText,
            iconURL: tracked.flatMap { tracked in
                tracked.store.flatMap { controller.releases[$0]?.iconURL ?? $0.defaultIconURL } ?? AppSources.shared.sourceApp(for: tracked)?.iconURL
            },
            app: tracked,
            symbol: tracked?.store?.fallbackSymbol ?? "app.fill"
        ) {
            if let target = tracked?.refreshTarget {
                PillButton(title: String(localized: "Refresh")) { controller.begin(target) }
            }
        }
    }

    private func detail(_ app: DeviceOps.DeviceApp, tracked: Bool) -> String {
        guard let expires = app.expires else {
            return String(localized: "Version \(app.version)")
        }
        let when = expires.formatted(.relative(presentation: .named))
        let state = expires < .now ? String(localized: "Expired \(when)") : String(localized: "Expires \(when)")
        return tracked ? state : String(localized: "\(state) · signed elsewhere")
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            apps = try await DeviceOps.listApps().filter(\.debuggable).sorted {
                ($0.expires ?? .distantFuture) < ($1.expires ?? .distantFuture)
            }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func delete(_ app: DeviceOps.DeviceApp) {
        Task {
            do {
                try await DeviceOps.run(["op": "remove_app", "bundleId": app.bundleID])
                if let tracked = controller.apps.first(where: { $0.bundleID == app.bundleID }) { controller.forget(tracked) }
                await load()
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}
