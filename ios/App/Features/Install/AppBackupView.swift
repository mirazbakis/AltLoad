import SwiftUI
import UniformTypeIdentifiers

/// Your Apps › an app › App Data: copies of its data, made while it stays installed.
struct AppBackupView: View {
    let app: InstalledApp

    @Environment(\.dismiss) private var dismiss
    @State private var info: AppBackup.Info?
    @State private var stage: (text: String, fraction: Double?)?
    @State private var problem: String?
    @State private var done: String?
    @State private var restoring = false
    @State private var importing = false
    @State private var shared: SharedFiles?

    var body: some View {
        NavigationStack {
            List {
                if let stage {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(stage.text).font(.subheadline)
                            GlassProgressBar(value: stage.fraction ?? 0)
                        }
                        .padding(.vertical, 4)
                    }
                    .auroraRow()
                }
                Section {
                    if let info {
                        LabeledContent(String(localized: "Made"), value: info.date.formatted(date: .abbreviated, time: .shortened))
                        LabeledContent(String(localized: "Size"), value: ByteCountFormatter.string(fromByteCount: info.size, countStyle: .file))
                    } else {
                        Text("No backup yet.").foregroundStyle(Aurora.secondaryText)
                    }
                    Button(String(localized: "Back Up Now"), systemImage: "arrow.up.doc") { run { try await backUp() } }
                } footer: {
                    Text("Close \(app.name) in the app switcher first. A new backup replaces the one before it. Data in shared folders isn't included, because iOS doesn't let AltLoad read it.")
                }
                .disabled(stage != nil)
                .auroraRow()

                Section {
                    if info != nil {
                        Button(String(localized: "Restore Backup"), systemImage: "arrow.down.doc") { restoring = true }
                        Button(String(localized: "Export as .zip"), systemImage: "square.and.arrow.up") {
                            run { shared = SharedFiles(urls: [try await AppBackup.export(app.bundleID, name: app.name)]) }
                        }
                    }
                    Button(String(localized: "Import a .zip"), systemImage: "square.and.arrow.down") { importing = true }
                    if info != nil {
                        Button(String(localized: "Delete Backup"), systemImage: "trash", role: .destructive) {
                            AppBackup.delete(app.bundleID)
                            info = nil
                        }
                    }
                }
                .disabled(stage != nil)
                .auroraRow()
            }
            .auroraListBackground()
            .navigationTitle(app.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() }.disabled(stage != nil) }
            }
            .filePicker(isPresented: $importing, types: [.zip, .data], extensions: ["zip"]) { result in
                guard let url = try? result.get() else { return }
                run {
                    try await AppBackup.import(url, for: app.bundleID)
                    done = String(localized: "The backup was added. Tap Restore Backup to put it in the app.")
                }
            }
            .alert(String(localized: "Restore this backup?"), isPresented: $restoring) {
                Button(String(localized: "Restore"), role: .destructive) { run { try await restore() } }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text("Files in \(app.name) with the same names are replaced. Close the app first.")
            }
            .alert(done ?? "", isPresented: Binding(get: { done != nil }, set: { if !$0 { done = nil } })) { Button("OK", role: .cancel) {} }
            .problemAlert($problem)
            .shareSheet($shared)
        }
        .interactiveDismissDisabled(stage != nil)
        .onAppear { info = AppBackup.info(for: app.bundleID) }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        guard stage == nil else { return }
        stage = (String(localized: "Getting ready…"), nil)
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            do { try await work() } catch { problem = error.localizedDescription }
            stage = nil
            info = AppBackup.info(for: app.bundleID)
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private func backUp() async throws {
        let shared = try await AppBackup.make(app.bundleID) { stage = ($0, $1) }
        done = shared
            ? String(localized: "Backed up. \(app.name) also keeps data in a shared folder, which isn't in the backup.")
            : String(localized: "Backed up.")
    }

    private func restore() async throws {
        try await AppBackup.restore(app.bundleID) { stage = ($0, $1) }
        done = String(localized: "The data is back. Open \(app.name) to see it.")
    }
}
