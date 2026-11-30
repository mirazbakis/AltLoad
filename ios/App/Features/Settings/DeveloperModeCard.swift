import SwiftUI

/// Settings › Developer Mode: whether it's on, and ways to turn it on.
struct DeveloperModeCard: View {
    @ObservedObject private var pairings = PairingStore.shared
    @State private var on: Bool?
    @State private var working = false
    @State private var confirming = false
    @State private var message: String?

    private let revealed = String(localized: "Open iOS Settings › Privacy & Security › Developer Mode and turn it on.")

    var body: some View {
        CardSection(title: "Developer Mode", symbol: "hammer.fill") {
            HStack {
                Text(status).font(.subheadline)
                Spacer()
                if working {
                    ProgressView()
                } else {
                    Button(String(localized: "Check")) { perform(.status) }
                        .font(.footnote.weight(.semibold))
                        .disabled(pairings.selfPairing == nil)
                }
            }
            .frame(minHeight: 44)
            if on != true {
                Button { perform(.reveal) } label: {
                    Label(String(localized: "Show in iOS Settings"), systemImage: "eye").frame(maxWidth: .infinity)
                }
                .buttonStyle(AltLoadButtonStyle())
                .disabled(working || pairings.selfPairing == nil)
                Button { confirming = true } label: {
                    Label(String(localized: "Turn On and Restart"), systemImage: "power").frame(maxWidth: .infinity)
                }
                .buttonStyle(AltLoadButtonStyle(prominent: false))
                .disabled(working || pairings.selfPairing == nil)
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(Aurora.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Sideloaded apps and JIT need Developer Mode. AltLoad needs LocalDevVPN on and this iPhone's pairing file to change it. iOS doesn't let it be turned on from here while a passcode is set.")
                .font(.caption)
                .foregroundStyle(Aurora.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert(String(localized: "Turn on Developer Mode?"), isPresented: $confirming) {
            Button(String(localized: "Restart")) { perform(.enable) }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text("This iPhone restarts. After it's unlocked, iOS asks you to confirm.")
        }
    }

    private var status: String {
        switch on {
        case true?: String(localized: "On")
        case false?: String(localized: "Off")
        case nil: String(localized: "Not checked yet")
        }
    }

    private func perform(_ action: DeviceOps.DeveloperModeAction) {
        working = true
        message = nil
        Task {
            defer { working = false }
            do {
                let wasOn = try await DeviceOps.developerMode(action)
                on = wasOn
                guard !wasOn else { return }
                switch action {
                case .status: break
                case .reveal: message = revealed
                case .enable: message = String(localized: "This iPhone is restarting.")
                }
            } catch {
                message = error.localizedDescription
                // iOS refuses to turn it on with a passcode set; its own switch still works.
                if action == .enable, (try? await DeviceOps.developerMode(.reveal)) == false {
                    message = String(localized: "iOS wouldn't turn it on from here.") + " " + revealed
                }
            }
        }
    }
}
