import SwiftUI

/// Tools › Live Logs: what an app writes while it runs.
struct LiveLogsView: View {
    @ObservedObject private var logs = LiveLogs.shared
    @ObservedObject private var controller = InstallController.shared
    @State private var process = ""
    @State private var search = ""
    @State private var onlyProblems = false
    @State private var shared: SharedFiles?
    @State private var names: [String] = []

    private var shown: [LiveLogs.Line] {
        logs.lines.filter {
            (!onlyProblems || $0.isProblem) && (search.isEmpty || $0.text.localizedCaseInsensitiveContains(search) || $0.process.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        List {
            Section {
                Picker(String(localized: "App"), selection: $process) {
                    Text("Everything").tag("")
                    ForEach(names, id: \.self) { Text($0).tag($0) }
                }
                .disabled(logs.running)
                Toggle(String(localized: "Only Errors"), isOn: $onlyProblems)
                Button {
                    logs.running ? logs.stop() : logs.start(process: process.isEmpty ? nil : process)
                } label: {
                    Label(logs.running ? String(localized: "Stop") : String(localized: "Start"), systemImage: logs.running ? "stop.fill" : "play.fill")
                }
            } footer: {
                Text("Start, then use the app. Logs can hold private things, so look before you share them.")
            }
            .auroraRow()

            Section {
                if shown.isEmpty {
                    Text(logs.running ? String(localized: "Waiting…") : String(localized: "Nothing here yet."))
                        .foregroundStyle(Aurora.secondaryText)
                }
                ForEach(shown.suffix(500).reversed()) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(line.date.formatted(date: .omitted, time: .standard)) · \(line.process)")
                            .font(.caption2).foregroundStyle(line.isProblem ? Aurora.danger : Aurora.secondaryText)
                        Text(verbatim: line.text).font(.caption.monospaced()).lineLimit(8)
                    }
                    .contextMenu {
                        Button(String(localized: "Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = line.plain }
                    }
                }
            } footer: {
                if logs.missed > 0 { Text("iOS wrote too much at once: \(logs.missed) lines were left out. Pick one app to see all of its lines.") }
            }
            .auroraRow()
        }
        .auroraListBackground()
        .searchable(text: $search)
        .navigationTitle(String(localized: "Live Logs"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(String(localized: "Clear")) { logs.clear() }.disabled(logs.lines.isEmpty)
            Button { shared = logs.file(shown).map { SharedFiles(urls: [$0]) } } label: { Label(String(localized: "Share"), systemImage: "square.and.arrow.up") }
                .disabled(shown.isEmpty)
        }
        .problemAlert($logs.problem)
        .shareSheet($shared)
        .task { names = await Self.processes(controller.apps) }
    }

    /// The executables of the user's apps, which is what iOS calls them in its log.
    private static func processes(_ apps: [InstalledApp]) async -> [String] {
        let installed = apps.map(\.bundleID)
        let found = try? await DeviceOps.run(["op": "list_apps"], interactive: false) as? [[String: Any]]
        let names = (found ?? []).filter { installed.contains($0["bundleId"] as? String ?? "") }.compactMap { $0["executable"] as? String }
        return Array(Set(names.isEmpty ? apps.map(\.name) : names)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
