import SwiftUI

/// Tools › History: what was installed, and installing it again.
struct InstallHistoryView: View {
    @ObservedObject private var history = InstallHistory.shared
    @ObservedObject private var controller = InstallController.shared
    @ObservedObject private var sources = AppSources.shared
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                if history.entries.isEmpty {
                    Text("Apps you install show up here, with a way back to older versions.").foregroundStyle(Aurora.secondaryText)
                }
                ForEach(history.entries) { entry in
                    HStack(spacing: 12) {
                        TwoLineRow(title: entry.name, detail: "\(entry.version) · \(entry.date.formatted(date: .abbreviated, time: .shortened))")
                        Spacer(minLength: 0)
                        if let way = history.way(entry) {
                            Button(String(localized: "Install")) { install(way) }
                                .buttonStyle(.borderless)
                                .disabled(controller.isBusy || sources.download != nil)
                        }
                    }
                    .swipeActions { Button(String(localized: "Delete"), role: .destructive) { history.remove(entry) } }
                }
            } footer: {
                Text("An app without Install isn't on this iPhone or in your sources any more. Stores install their newest version; pick an older one in Advanced Options.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "History"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button(String(localized: "Clear")) { history.clear() }.disabled(history.entries.isEmpty) }
        .problemAlert($problem)
        .task { if sources.sources.isEmpty, !sources.urls.isEmpty { await sources.refresh() } }
    }

    private func install(_ way: InstallHistory.Way) {
        switch way {
        case .store(let store): controller.begin(.store(store))
        case .file(let ipa): controller.begin(.ipa(ipa))
        case .source(let app, let version):
            // It was looked at when it was first installed.
            Task {
                do { controller.begin(.ipa(try await sources.downloadIPA(app, version))) } catch { problem = error.localizedDescription }
            }
        }
    }
}
