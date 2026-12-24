import SwiftUI

/// A free Apple ID can have 3 apps on an iPhone.
@MainActor
enum AppLimit {
    static let count = 3

    /// The apps that take one of the places of this free Apple ID, or [] when it has room
    /// for `target` or isn't free.
    static func full(for email: String, target: InstallTarget) -> [InstalledApp] {
        guard TeamSettings.shared.isFreeTeam(for: email) else { return [] }
        let controller = InstallController.shared
        // One that's there already keeps its place.
        guard !controller.apps.contains(where: { $0.refreshTarget == target && !controller.isDeactivated($0) }) else { return [] }
        return taking.count >= count ? taking : []
    }

    /// The apps that take a place now.
    static var taking: [InstalledApp] {
        let controller = InstallController.shared
        return controller.apps.filter { !controller.isDeactivated($0) && $0.signingCertID == nil && !$0.isExpired }
    }
}

/// Picks an app to take off for a while, so another one fits.
struct AppLimitSheet: View {
    /// Called once there's room.
    let done: () -> Void
    @ObservedObject private var controller = InstallController.shared
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    @State private var asking: InstalledApp?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(controller.apps.filter { !controller.isDeactivated($0) && $0.refreshTarget != nil && !SelfApp.isSelf($0.bundleID) }) { app in
                        Button { take(off: app) } label: {
                            HStack {
                                TwoLineRow(title: app.name, detail: moving(app) ?? String(localized: "Version \(app.version)"))
                                Spacer(minLength: 8)
                                if controller.moving?.bundleID == app.bundleID { ProgressView() } else { Text("Deactivate").font(.footnote.weight(.semibold)).foregroundStyle(Aurora.sky) }
                            }
                        }
                        .disabled(controller.moving != nil)
                    }
                } footer: {
                    Text("A free Apple ID can have \(AppLimit.count) apps on an iPhone at once. Pick one to take off for now. AltLoad saves its data first and puts it back when you tap Activate. Close that app before you do.")
                }
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(String(localized: "Make Room"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() }.disabled(controller.moving != nil) }
            }
            .problemAlert($problem)
            .alert(String(localized: "Some data can't be kept"), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { app in
                Button(String(localized: "Deactivate Anyway"), role: .destructive) { take(off: app, allowShared: true) }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: { app in
                Text("\(app.name) also keeps data in a shared folder that iOS deletes with the app. AltStore and SideStore keep their list of apps there. Nothing was removed yet.")
            }
        }
        .interactiveDismissDisabled(controller.moving != nil)
    }

    private func moving(_ app: InstalledApp) -> String? {
        controller.moving.flatMap { $0.bundleID == app.bundleID ? $0.stage : nil }
    }

    private func take(off app: InstalledApp, allowShared: Bool = false) {
        Task {
            do {
                if try await controller.deactivate(app, allowShared: allowShared) {
                    dismiss()
                    done()
                } else {
                    asking = app
                }
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}
