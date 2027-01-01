import SwiftUI

/// Settings › Connection Details: what the tunnel, the network and this iPhone look like
/// from here. For finding out why something doesn't connect.
struct ConnectionDetailsView: View {
    @ObservedObject private var link = MobileDataLink.shared
    @AppStorage(MobileDataLink.methodKey) private var method = MobileDataLink.Method.airplane.rawValue
    @State private var interfaces: [NetworkStatus.Interface] = []
    @State private var nearby: [SelfEndpoint] = []
    @State private var looking = false
    @State private var device: Device?
    @State private var deviceProblem: String?
    @State private var asking = false
    @State private var usesRouter = RouterLoopback.network != nil
    @State private var checkingRouter = false
    @State private var routerProblem: String?

    private struct Device: Decodable {
        let product: String
        let version: String
        let build: String
        let services: Int
        let diskImage: Bool?
        let developerMode: Bool?
    }

    var body: some View {
        List {
            Section(String(localized: "Tunnel")) {
                LabeledContent("VPN", value: LoopbackVPN.isActive ? String(localized: "Connected") : String(localized: "Not connected"))
                LabeledContent(String(localized: "Address"), value: LoopbackVPN.targetIP)
                LabeledContent(String(localized: "Network"), value: link.summary)
            }
            .auroraRow()

            Section {
                if let device {
                    LabeledContent(String(localized: "Model"), value: device.product)
                    LabeledContent("iOS", value: "\(device.version) (\(device.build))")
                    LabeledContent(String(localized: "Services"), value: device.services.formatted())
                    LabeledContent(String(localized: "Developer Mode"), value: word(device.developerMode, String(localized: "On"), String(localized: "Off")))
                    LabeledContent(String(localized: "Developer Disk Image"), value: word(device.diskImage, String(localized: "Mounted"), String(localized: "Not mounted")))
                }
                if let deviceProblem { Text(deviceProblem).font(.footnote).foregroundStyle(Aurora.danger).textSelection(.enabled) }
                Button { Task { await ask() } } label: {
                    HStack {
                        Text(device == nil ? String(localized: "Ask This iPhone") : String(localized: "Ask Again"))
                        Spacer()
                        if asking { ProgressView() }
                    }
                }
                .disabled(asking)
            } header: {
                Text("This iPhone")
            } footer: {
                Text("Connects through the tunnel, like an install does. The disk image is only needed for JIT, location and opening apps.")
            }
            .auroraRow()

            Section {
                if nearby.isEmpty { Text(looking ? String(localized: "Looking…") : String(localized: "Nothing found.")).foregroundStyle(Aurora.secondaryText) }
                ForEach(nearby, id: \.listID) { TwoLineRow(title: $0.host, detail: String(localized: "Port \(String($0.port))"), mono: true) }
            } header: {
                Text("Devices Nearby")
            } footer: {
                Text("iPhones and iPads on this Wi-Fi that answer to pairing, this one included.")
            }
            .auroraRow()

            Section {
                Toggle(isOn: Binding(get: { usesRouter }, set: setRouter)) {
                    HStack {
                        Text("My Router Does the VPN's Job")
                        if checkingRouter { ProgressView().padding(.leading, 6) }
                    }
                }
                .disabled(checkingRouter)
                if let routerProblem { Text(routerProblem).font(.footnote).foregroundStyle(Aurora.danger) }
            } footer: {
                Text("For a home router set up to send \(LoopbackVPN.targetIP) back to this iPhone. Only used on the Wi-Fi where you turn it on. Turn it on only at home.")
            }
            .auroraRow()

            Section(String(localized: "Network Interfaces")) {
                ForEach(interfaces) { TwoLineRow(title: "\($0.name) · \($0.kind)", detail: $0.address, mono: true) }
            }
            .auroraRow()

            Section {
                Picker(String(localized: "On mobile data"), selection: $method) {
                    Text("Airplane Mode").tag(MobileDataLink.Method.airplane.rawValue)
                    Text("Shortcuts").tag(MobileDataLink.Method.shortcuts.rawValue)
                }
                if method == MobileDataLink.Method.shortcuts.rawValue {
                    Text("Make two shortcuts in the Shortcuts app, each with one action, Set Mobile Data (Set Cellular Data in some regions):\n1. “\(MobileDataLink.offShortcut)”, set to Off\n2. “\(MobileDataLink.onShortcut)”, set to On\nThe names have to be exactly these.")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                    Button(String(localized: "Open Shortcuts")) { UIApplication.shared.open(URL(string: "shortcuts://create-shortcut")!) }
                }
            } footer: {
                Text("iOS refuses the connection while mobile data is on and there's no Wi-Fi. Airplane Mode is the recommended way. Shortcuts turns mobile data off and back on for you instead.")
            }
            .auroraRow()
        }
        .auroraListBackground()
        .navigationTitle(String(localized: "Connection Details"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await look() }
        .task { await look() }
    }

    private func word(_ value: Bool?, _ yes: String, _ no: String) -> String {
        value.map { $0 ? yes : no } ?? String(localized: "Unknown")
    }

    private func look() async {
        interfaces = NetworkStatus.interfaces
        looking = true
        nearby = await RemotePairingPort.nearby()
        looking = false
    }

    private func setRouter(_ on: Bool) {
        routerProblem = nil
        guard on else {
            RouterLoopback.turnOff()
            usesRouter = false
            return
        }
        checkingRouter = true
        Task {
            defer { checkingRouter = false }
            do {
                try await RouterLoopback.turnOn()
                usesRouter = true
            } catch {
                routerProblem = error.localizedDescription
            }
        }
    }

    private func ask() async {
        asking = true
        deviceProblem = nil
        defer { asking = false }
        do {
            let answer = try await DeviceOps.run(["op": "device_info"])
            device = try JSONDecoder().decode(Device.self, from: JSONSerialization.data(withJSONObject: answer))
        } catch {
            deviceProblem = error.localizedDescription
        }
    }
}

private extension SelfEndpoint {
    var listID: String { "\(host):\(port)" }
}

extension NetworkStatus {
    struct Interface: Identifiable {
        let name: String
        let address: String
        var id: String { name + address }

        var kind: String {
            if name.hasPrefix("en") { return String(localized: "Wi-Fi or cable") }
            if name.hasPrefix("pdp_ip") { return String(localized: "Mobile data") }
            if name.hasPrefix("utun") || name.hasPrefix("ipsec") { return "VPN" }
            if name.hasPrefix("bridge") || name.hasPrefix("ap") { return String(localized: "Personal Hotspot") }
            if name.hasPrefix("lo") { return String(localized: "This device") }
            return String(localized: "Other")
        }
    }

    /// Every interface that's up, with its addresses.
    static var interfaces: [Interface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var result: [Interface] = []
        var cursor = head
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr, (entry.pointee.ifa_flags & UInt32(IFF_UP)) != 0,
                  [AF_INET, AF_INET6].contains(Int32(addr.pointee.sa_family)) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: host)
            // Every interface has one of these, and they only mean something on their own link.
            if text.hasPrefix("fe80") { continue }
            let found = Interface(name: String(cString: entry.pointee.ifa_name), address: text)
            if !result.contains(where: { $0.id == found.id }) { result.append(found) }
        }
        return result
    }
}
