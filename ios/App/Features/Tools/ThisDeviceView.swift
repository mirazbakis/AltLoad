import SwiftUI

/// Tools › This iPhone: battery, storage and a restart.
struct ThisDeviceView: View {
    struct Status: Decodable {
        struct Battery: Decodable {
            let charge: Int?
            let cycles: Int?
            let design: Int?
            let full: Int?
            let health: Int?
            let temperature: Double?
            let charging: Bool?
        }
        struct Storage: Decodable { let total: Int64; let free: Int64 }
        let product: String
        let version: String
        let build: String
        let battery: Battery?
        let storage: Storage?
    }

    @State private var status: Status?
    @State private var loading = false
    @State private var problem: String?
    @State private var restarting = false

    var body: some View {
        List {
            if status == nil {
                Section {
                    if loading { ProgressView().frame(maxWidth: .infinity) } else { Text("Nothing read yet.").foregroundStyle(Aurora.secondaryText) }
                }
                .auroraRow()
            }
            if let status {
                Section {
                    row(String(localized: "Model"), status.product)
                    row("iOS", "\(status.version) (\(status.build))")
                }
                .auroraRow()
                if let battery = status.battery {
                    Section(String(localized: "Battery")) {
                        row(String(localized: "Charge"), battery.charge.map { percent($0) + (battery.charging == true ? " ⚡︎" : "") })
                        row(String(localized: "Health"), battery.health.map(percent))
                        row(String(localized: "Charge Cycles"), battery.cycles?.formatted())
                        row(String(localized: "Capacity"), battery.full.flatMap { full in battery.design.map { "\(full.formatted()) / \($0.formatted()) mAh" } })
                        row(String(localized: "Temperature"), battery.temperature.map { Measurement(value: $0, unit: UnitTemperature.celsius).formatted(.measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(1)))) })
                    }
                    .auroraRow()
                }
                if let storage = status.storage, storage.total > 0 {
                    Section(String(localized: "Storage")) {
                        GlassProgressBar(value: 1 - Double(storage.free) / Double(storage.total))
                        row(String(localized: "Free"), storage.free.formatted(.byteCount(style: .file)))
                        row(String(localized: "Total"), storage.total.formatted(.byteCount(style: .file)))
                    }
                    .auroraRow()
                }
            }
            Section {
                Button(String(localized: "Restart This iPhone"), role: .destructive) { restarting = true }
            } footer: {
                Text("You need your passcode afterwards, and the VPN has to be turned on again.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "This iPhone"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { Task { await load() } } label: { Label(String(localized: "Reload"), systemImage: "arrow.clockwise") }.disabled(loading)
        }
        .task { if status == nil { await load() } }
        .problemAlert($problem)
        .alert(String(localized: "Restart this iPhone?"), isPresented: $restarting) {
            Button(String(localized: "Restart"), role: .destructive) { restart() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
    }

    private func percent(_ n: Int) -> String { (Double(n) / 100).formatted(.percent.precision(.fractionLength(0))) }

    @ViewBuilder
    private func row(_ title: String, _ value: String?) -> some View {
        if let value, !value.isEmpty { LabeledContent(title, value: value) }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let result = try await DeviceOps.run(["op": "device_status"])
            status = try JSONDecoder().decode(Status.self, from: JSONSerialization.data(withJSONObject: result))
        } catch {
            problem = error.localizedDescription
        }
    }

    private func restart() {
        Task {
            do { try await DeviceOps.run(["op": "restart_device"]) } catch { problem = error.localizedDescription }
        }
    }
}
