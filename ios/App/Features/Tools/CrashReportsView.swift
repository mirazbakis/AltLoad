import SwiftUI

/// Tools › Crash Reports: which apps crashed, and why.
struct CrashReportsView: View {
    @ObservedObject private var controller = InstallController.shared
    @State private var entries: [CrashEntry] = []
    @State private var loading = false
    @State private var loaded = false
    @State private var everything = false
    @State private var problem: String?
    @State private var clearing = false

    /// Reports are named after the process, which usually has the app's name.
    private var mine: [CrashEntry] {
        let names = Set(controller.apps.map { Self.plain($0.name) })
        return entries.filter { names.contains(Self.plain($0.process)) }
    }

    private var shown: [CrashEntry] { everything ? entries : mine }

    private static func plain(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }

    var body: some View {
        List {
            Section {
                Picker(String(localized: "Apps"), selection: $everything) {
                    Text("Your Apps").tag(false)
                    Text("All").tag(true)
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
                if loading, entries.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Reading crash reports…").foregroundStyle(Aurora.secondaryText)
                    }
                } else if loaded, shown.isEmpty {
                    Text("No crashes. iOS deletes old reports by itself.").foregroundStyle(Aurora.secondaryText)
                }
                ForEach(shown) { entry in
                    NavigationLink { CrashReportView(entry: entry) } label: {
                        TwoLineRow(title: entry.process, detail: entry.when?.formatted(date: .abbreviated, time: .shortened) ?? entry.date)
                    }
                    .swipeActions { Button(String(localized: "Delete"), role: .destructive) { remove([entry]) } }
                }
            }
            .auroraRow()

            if !shown.isEmpty {
                Section { Button(String(localized: "Delete All"), role: .destructive) { clearing = true } }.auroraRow()
            }
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Crash Reports"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { Task { await load() } } label: { Label(String(localized: "Reload"), systemImage: "arrow.clockwise") }.disabled(loading)
        }
        .task { if !loaded { await load() } }
        .problemAlert($problem)
        .alert(String(localized: "Delete these reports?"), isPresented: $clearing) {
            Button(String(localized: "Delete"), role: .destructive) { remove(shown) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            entries = try await CrashEntry.all()
            loaded = true
        } catch {
            problem = error.localizedDescription
        }
    }

    private func remove(_ gone: [CrashEntry]) {
        Task {
            do {
                try await CrashEntry.remove(gone)
                entries.removeAll { gone.contains($0) }
            } catch {
                problem = error.localizedDescription
                await load()
            }
        }
    }
}

/// One crash: what happened in plain words, then the report itself.
private struct CrashReportView: View {
    let entry: CrashEntry
    @State private var file: URL?
    @State private var text = ""
    @State private var report: CrashReport?
    @State private var problem: String?

    private static let longest = 60_000

    var body: some View {
        List {
            if file == nil, problem == nil {
                ProgressView().frame(maxWidth: .infinity).auroraRow()
            }
            if let report {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(report.title).font(.headline)
                        Text(report.advice).font(.subheadline).foregroundStyle(Aurora.secondaryText)
                    }
                    .padding(.vertical, 4)
                }
                .auroraRow()
                Section {
                    row(String(localized: "App"), report.app)
                    row(String(localized: "Version"), report.version)
                    row(String(localized: "Bundle ID"), report.bundleID)
                    row("iOS", report.system)
                    row(String(localized: "Error"), report.signal)
                }
                .textSelection(.enabled)
                .auroraRow()
            }
            if !text.isEmpty {
                Section(String(localized: "Report")) {
                    Text(text).font(.caption2.monospaced()).textSelection(.enabled)
                }
                .auroraRow()
            }
        }
        .auroraListBackground()
        .navigationTitle(entry.process)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let file { ShareLink(item: file) } }
        .problemAlert($problem)
        .task {
            guard file == nil else { return }
            do {
                let saved = try await entry.save()
                let whole = String(decoding: try Data(contentsOf: saved), as: UTF8.self)
                report = CrashReport(whole)
                text = String(whole.prefix(Self.longest))
                file = saved
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(title, value: value) }
    }
}
