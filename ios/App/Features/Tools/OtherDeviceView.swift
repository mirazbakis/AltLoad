import SwiftUI

/// Tools › Another iPhone: pair with someone else's iPhone on the same Wi-Fi and
/// install a store on it from here.
struct OtherDeviceView: View {
    @ObservedObject private var pairing = PairingController.shared
    @ObservedObject private var store = PairingStore.shared
    @ObservedObject private var controller = InstallController.shared
    @State private var app: StoreApp = .altstore

    var body: some View {
        AuroraScreen {
            Text("Both iPhones need the same Wi-Fi, and the other one needs iOS 27 with Developer Mode on. Use its owner's Apple ID, or yours if you keep it signed.")
                .font(.footnote)
                .foregroundStyle(Aurora.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)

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
            case .showPin(let pin) where pairing.forAnotherDevice:
                VStack(spacing: 18) {
                    Text("Enter this code on the other iPhone").font(.headline)
                    GlassCodeView(code: pin)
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

            if !store.others.isEmpty {
                VStack(spacing: 10) {
                    SectionLabel(title: "Other iPhones", trailing: "\(store.others.count)")
                    GlassCard {
                        HStack {
                            Text("Install").font(.subheadline.weight(.semibold))
                            Spacer()
                            Picker(String(localized: "App"), selection: $app) {
                                ForEach(StoreApp.allCases) { Text($0.name).tag($0) }
                            }
                            .pickerStyle(.menu)
                            .tint(Aurora.sky)
                        }
                    }
                    ForEach(store.others) { device in
                        AppBannerRow(
                            name: device.displayName,
                            detail: String(localized: "Paired \(device.date.formatted(.relative(presentation: .named)))"),
                            detailColor: Aurora.secondaryText,
                            iconURL: nil,
                            symbol: "iphone.gen3"
                        ) {
                            PillButton(title: String(localized: "Install")) { controller.begin(.store(app), on: device) }
                        }
                        .contextMenu {
                            Button(String(localized: "Forget"), systemImage: "trash", role: .destructive) { store.delete(device) }
                        }
                    }
                }
            }
        }
        .navigationTitle(String(localized: "Another iPhone"))
        .toolbarTitleDisplayMode(.inline)
    }
}
