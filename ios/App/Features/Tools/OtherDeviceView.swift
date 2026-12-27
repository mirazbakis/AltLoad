import SwiftUI
import UniformTypeIdentifiers

/// Tools › Another iPhone: pair with someone else's iPhone on the same Wi-Fi and
/// install a store on it from here.
struct OtherDeviceView: View {
    @ObservedObject private var pairing = PairingController.shared
    @ObservedObject private var store = PairingStore.shared
    @ObservedObject private var controller = InstallController.shared
    @State private var app: StoreApp = .altstore
    @State private var selectedID: String?
    @State private var email = ""
    @State private var password = ""
    @State private var host = ""
    @State private var port = "49152"
    /// An IPA of the user's, in place of one of the stores.
    @State private var ipa: URL?
    @State private var picking = false
    @State private var customizing = false
    @State private var problem: String?

    private var device: SavedPairing? {
        store.others.first { $0.id == selectedID } ?? store.others.first
    }

    private var trimmedHost: String { host.trimmingCharacters(in: .whitespaces) }

    /// Empty (AltLoad looks for it) or an IPv4 address.
    private var hostIsValid: Bool {
        if trimmedHost.isEmpty { return true }
        let parts = trimmedHost.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
    }

    private var portNumber: Int? { Int(port).flatMap { (1...65535).contains($0) ? $0 : nil } }

    private var canInstall: Bool {
        device != nil && !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
            && hostIsValid && portNumber != nil && !controller.isBusy
    }

    var body: some View {
        AuroraScreen {
            switch pairing.phase {
            case .waiting where pairing.forAnotherDevice:
                GlassCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Waiting for the other iPhone…").foregroundStyle(.secondary)
                        }
                        GuideStep(number: 1, text: "On the other iPhone, open **Settings**")
                        GuideStep(number: 2, text: "**Privacy & Security › Developer Mode**")
                        GuideStep(number: 3, text: "Scroll down and tap **Pair with AltLoad**")
                    }
                }
                GlassActionButton(title: "Cancel") { pairing.cancel() }
            case .showPin(let pin) where pairing.forAnotherDevice:
                VStack(spacing: 18) {
                    Text("Enter this code on the other iPhone").font(.headline)
                    GlassCodeView(code: pin)
                    GlassActionButton(title: "Cancel") { pairing.cancel() }
                }
            case .failed(let message) where pairing.forAnotherDevice:
                GlassCard(tint: Aurora.danger) {
                    Text(message).font(.footnote).textSelection(.enabled)
                }
                GlassActionButton(title: "Try Again", systemImage: "arrow.clockwise", prominent: true) {
                    pairing.reset()
                    pairing.start(forAnotherDevice: true)
                }
            default:
                GlassActionButton(title: "Pair Another iPhone", systemImage: "plus", prominent: store.others.isEmpty) {
                    pairing.reset()
                    pairing.start(forAnotherDevice: true)
                }
                .disabled(pairing.isRunning || !PairingController.canPairOnDevice)
            }

            VStack(spacing: 10) {
                SectionLabel(title: "iPhone")
                if store.others.isEmpty {
                    Text("Pair the other iPhone first. It needs iOS 27 with Developer Mode on, and the same Wi-Fi as this iPhone, or this iPhone's Personal Hotspot.")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(store.others) { other in
                    deviceRow(other)
                        .contextMenu {
                            Button(String(localized: "Forget"), systemImage: "trash", role: .destructive) { store.delete(other) }
                        }
                }
                HStack(spacing: 10) {
                    TextField(String(localized: "IP address (automatic)"), text: $host)
                        .keyboardType(.numbersAndPunctuation)
                        .inputField()
                    TextField(String(localized: "Port"), text: $port)
                        .keyboardType(.numberPad)
                        .inputField()
                        .frame(width: 96)
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                if !hostIsValid || portNumber == nil {
                    Text("Enter an address like 192.168.1.20 and a port from 1 to 65535.")
                        .font(.caption)
                        .foregroundStyle(Aurora.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            VStack(spacing: 10) {
                SectionLabel(title: "Sign in")
                TextField(String(localized: "Apple ID"), text: $email)
                    .textContentType(.username)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .inputField()
                SecureField(String(localized: "Password"), text: $password)
                    .textContentType(.password)
                    .inputField()
            }

            VStack(spacing: 10) {
                SectionLabel(title: "App")
                Menu {
                    Picker(String(localized: "App"), selection: $app) {
                        ForEach(StoreApp.allCases) { Text($0.name).tag($0) }
                    }
                    .onChange(of: app) { ipa = nil }
                    Button(String(localized: "IPA from Files…"), systemImage: "folder") { picking = true }
                    if ipa != nil {
                        Button(String(localized: "Use \(app.name) Instead"), systemImage: "arrow.uturn.backward") { ipa = nil }
                    }
                } label: {
                    HStack {
                        Text(ipa.map { InstallTarget.ipa($0).title } ?? app.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Aurora.frost)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").foregroundStyle(Aurora.secondaryText)
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .cardSurface(radius: 18)
                }
                if let ipa {
                    GlassActionButton(title: "Customize", systemImage: "paintbrush.pointed.fill") { customizing = true }
                        .fullScreenCover(isPresented: $customizing) { CustomizeView(ipa: ipa).auroraTheme() }
                }
                GlassActionButton(title: "Install", systemImage: "arrow.down.circle.fill", prominent: true, action: install)
                    .disabled(!canInstall)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(String(localized: "Another iPhone"))
        .toolbarTitleDisplayMode(.inline)
        .filePicker(isPresented: $picking, types: UTType.ipaFiles, extensions: ["ipa"]) { result in
            do { ipa = try StoreCatalog.importIPA(from: result.get()) } catch { problem = error.localizedDescription }
        }
        .problemAlert($problem)
    }

    private func deviceRow(_ other: SavedPairing) -> some View {
        let selected = other.id == device?.id
        return Button { selectedID = other.id } label: {
            HStack(spacing: 14) {
                IconTile(symbol: "iphone.gen3", tint: Aurora.accentDeep, size: 34)
                Text(other.displayName).font(.system(size: 17, weight: .semibold)).foregroundStyle(Aurora.frost)
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(selected ? Aurora.accent : Aurora.secondaryText)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 56)
            .cardSurface(radius: 18)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func install() {
        guard let device, let portNumber else { return }
        let credentials = AppleIDCredentials(email: email.trimmingCharacters(in: .whitespaces), password: password)
        password = ""
        controller.install(ipa.map { .ipa($0) } ?? .store(app), on: device, host: trimmedHost, port: portNumber, credentials: credentials)
    }
}
