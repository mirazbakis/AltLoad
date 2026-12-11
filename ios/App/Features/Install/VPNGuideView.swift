import Combine
import SwiftUI
import UIKit

/// Sets up the loopback VPN in three picture steps, one per screen: get WireGuard,
/// hand it the AltLoad tunnel, flip its switch. Each screen says one thing and has one
/// button, and the guide moves on by itself where iOS lets AltLoad notice.
struct VPNGuideView: View {
    var onConnected: (() -> Void)? = nil

    enum Step: Int, CaseIterable { case get, add, flip, done }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("vpn.guideStep") private var savedStep = 0
    @State private var step = Step.get
    @State private var wentToAppStore = false
    @State private var showShare = false
    @State private var showHelp = false
    @State private var showOptions = false
    @State private var finishing = false
    @StateObject private var reader = StepReader()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                dots
                ScrollView {
                    page
                        .id(step)
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                        .frame(maxWidth: 520)
                        .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                buttons
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                    .frame(maxWidth: 520)
            }
            .background(AppBackground())
            .navigationTitle("VPN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { reader.toggle("\(title). \(detail)") } label: {
                        Label(String(localized: "Read aloud"), systemImage: reader.isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } }
            }
        }
        .onAppear(perform: start)
        .onDisappear { reader.stop() }
        .onReceive(timer) { _ in check() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            check()
            // Back from the App Store: WireGuard is most likely there now.
            if step == .get, wentToAppStore { go(.add) }
        }
        .sheet(isPresented: $showShare) {
            ConfigShareSheet { handedOver in
                showShare = false
                if handedOver { go(.flip) }
            }
            .presentationDetents([.medium, .large])
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showOptions) { VPNOptionsView().auroraTheme() }
        .alert(String(localized: "Let's fix it"), isPresented: $showHelp) {
            if step == .add {
                Button(String(localized: "Get WireGuard again")) { go(.get) }
            } else if step == .flip {
                Button(String(localized: "Add AltLoad again")) { go(.add) }
            }
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(helpText)
        }
    }

    // MARK: - Moving along

    private func start() {
        LoopbackVPN.startResponder()
        if LoopbackVPN.isActive {
            step = .done
        } else if LoopbackVPN.wasSetUp {
            step = .flip
        } else {
            step = Step(rawValue: min(savedStep, Step.flip.rawValue)) ?? .get
        }
    }

    private func go(_ next: Step) {
        reader.stop()
        wentToAppStore = false
        if next != .done { savedStep = next.rawValue }
        withAnimation(.spring(duration: 0.4)) { step = next }
    }

    /// The tunnel came up: say so, then carry on with whatever was waiting for it.
    private func check() {
        guard !finishing, step != .done, LoopbackVPN.isActive else { return }
        finishing = true
        LoopbackVPN.logState()
        go(.done)
        Task { @MainActor in
            defer { finishing = false }
            let back = VPNGuide.shared.returnTo
            guard back != nil || onConnected != nil else { return }
            // Long enough to see the check mark.
            try? await Task.sleep(for: .seconds(1.5))
            if let back {
                // An app asked through localdevvpn://: go back to it, as LocalDevVPN did.
                VPNGuide.shared.returnTo = nil
                LoopbackVPN.returnAfterAMoment(to: back)
            }
            onConnected?()
            dismiss()
        }
    }

    // MARK: - Words

    private var title: String {
        switch step {
        case .get: String(localized: "Get WireGuard")
        case .add: String(localized: "Give it AltLoad")
        case .flip: String(localized: "Flip the switch")
        case .done: String(localized: "All done!")
        }
    }

    private var detail: String {
        switch step {
        case .get: String(localized: "It's a free app. Tap the blue button, get the app, then come back here.")
        case .add: String(localized: "Tap the blue button. Tap WireGuard. If your iPhone asks, tap Allow.")
        case .flip: String(localized: "Open the WireGuard app. Tap the switch next to AltLoad. Then come back here.")
        case .done: String(localized: "The VPN is on. You can use AltLoad now.")
        }
    }

    private var helpText: String {
        switch step {
        case .get, .done: ""
        case .add: String(localized: "No WireGuard in the list? Slide the row of apps to the left and tap More. If it isn't there either, get the app first.")
        case .flip: String(localized: "No AltLoad in WireGuard? Add it again. If the switch turns itself off, turn off any other VPN first.")
        }
    }

    // MARK: - Pieces

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach([Step.get, .add, .flip], id: \.self) { item in
                Capsule()
                    .fill(item.rawValue < step.rawValue ? Aurora.success : item == step ? Aurora.accent : Aurora.frost.opacity(0.15))
                    .frame(height: 5)
            }
        }
        .frame(maxWidth: 180)
        .padding(.top, 8)
        .accessibilityElement()
        .accessibilityLabel(step == .done ? String(localized: "Done") : String(localized: "Step \(step.rawValue + 1) of 3"))
    }

    private var page: some View {
        VStack(spacing: 26) {
            Group {
                switch step {
                case .get: StorePicture()
                case .add: SharePicture()
                case .flip: SwitchPicture()
                case .done: DonePicture()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 250)
            .accessibilityHidden(true)
            GuideWords(title: title, detail: detail)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: 6) {
            switch step {
            case .get:
                GlassActionButton(title: "Get WireGuard", systemImage: "arrow.down.app.fill", prominent: true) {
                    wentToAppStore = true
                    openURL(LoopbackVPN.wireGuardAppStoreURL)
                }
                QuietButton(title: "I already have it") { go(.add) }
            case .add:
                GlassActionButton(title: "Add to WireGuard", systemImage: "square.and.arrow.up", prominent: true) { showShare = true }
                QuietButton(title: "I need help") { showHelp = true }
            case .flip:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Waiting for the switch…").font(.body.weight(.medium)).foregroundStyle(Aurora.secondaryText)
                }
                .frame(minHeight: 50)
                QuietButton(title: "I need help") { showHelp = true }
            case .done:
                GlassActionButton(title: "Done", systemImage: "checkmark", prominent: true) { dismiss() }
                QuietButton(title: "More options") { showOptions = true }
            }
        }
    }
}

// MARK: - Pictures

/// A stand-in for WireGuard's icon: a plain shield tile, not its logo.
private struct ShieldTile: View {
    var size: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(Color(red: 0.53, green: 0.16, blue: 0.20).gradient)
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}

private struct StorePicture: View {
    var body: some View {
        HStack(spacing: 14) {
            ShieldTile(size: 64)
            Text(verbatim: "WireGuard").font(.system(size: 19, weight: .semibold)).foregroundStyle(Aurora.frost)
            Spacer(minLength: 0)
            Text("Get")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 34)
                .background(Aurora.accent, in: .capsule)
                .overlay(alignment: .bottomTrailing) { TapFinger().offset(x: 12, y: 28) }
        }
        .pictureFrame()
    }
}

private struct SharePicture: View {
    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
                blank
                VStack(spacing: 6) {
                    ShieldTile(size: 60)
                        .overlay(alignment: .bottomTrailing) { TapFinger().offset(x: 30, y: 4) }
                    Text(verbatim: "WireGuard").font(.system(size: 12, weight: .medium)).foregroundStyle(Aurora.frost)
                }
                .zIndex(1)
                blank
            }
            .pictureFrame()
            Image(systemName: "arrow.down").font(.system(size: 18, weight: .bold)).foregroundStyle(Aurora.secondaryText)
            Text("Allow")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 170, height: 46)
                .background(Aurora.accent, in: .capsule)
        }
    }

    private var blank: some View {
        RoundedRectangle(cornerRadius: 13.5, style: .continuous)
            .fill(Aurora.frost.opacity(0.08))
            .frame(width: 60, height: 60)
    }
}

private struct SwitchPicture: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var on = false
    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                ShieldTile(size: 34)
                Text(verbatim: "WireGuard").font(.system(size: 17, weight: .semibold)).foregroundStyle(Aurora.frost)
                Spacer(minLength: 0)
            }
            HStack {
                Text(verbatim: "AltLoad").font(.system(size: 21, weight: .semibold)).foregroundStyle(Aurora.frost)
                Spacer()
                Capsule()
                    .fill(on ? Aurora.success : Aurora.frost.opacity(0.2))
                    .frame(width: 64, height: 38)
                    .overlay(alignment: on ? .trailing : .leading) { Circle().fill(.white).padding(3) }
                    .overlay(alignment: .bottomTrailing) { TapFinger().offset(x: 18, y: 32) }
            }
            .padding(16)
            .background(Aurora.frost.opacity(0.07), in: .rect(cornerRadius: 18, style: .continuous))
        }
        .pictureFrame()
        .task {
            if still { on = true; return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.2))
                withAnimation(.spring(duration: 0.35)) { on.toggle() }
            }
        }
    }
}

// MARK: - Handing the tunnel over

/// The share sheet for the tunnel file, without the actions that don't help here, so
/// WireGuard is easy to spot. Says whether it was handed to an app.
private struct ConfigShareSheet: UIViewControllerRepresentable {
    let finished: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: [LoopbackVPN.configFileURL], applicationActivities: nil)
        sheet.excludedActivityTypes = [.airDrop, .copyToPasteboard, .mail, .message, .print, .markupAsPDF, .addToReadingList,
                                       .assignToContact, .openInIBooks, .init(rawValue: "com.apple.DocumentManagerUICore.SaveToFiles")]
        // Saving the file somewhere isn't handing it to WireGuard, so that doesn't count.
        sheet.completionWithItemsHandler = { activity, completed, _, _ in
            finished(completed && activity?.rawValue.contains("SaveToFiles") != true)
        }
        return sheet
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Options

/// What most people never need: staying on, the shortcut, and answering other apps.
private struct VPNOptionsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var usesShortcut = LoopbackVPN.usesShortcut
    @State private var keepAnswering = LoopbackVPN.keepAnswering
    @State private var showShortcutSteps = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Keep it on").font(.body.weight(.semibold))
                        note("In WireGuard, tap AltLoad, then Edit. Turn on On-Demand for Wi-Fi and Cellular.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .cardSurface(radius: 18)

                    shortcut

                    Toggle(isOn: $keepAnswering) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Work for other apps").font(.body.weight(.semibold))
                            note("Keeps AltLoad running in the background so SideStore, StikDebug and other apps built for LocalDevVPN can use the tunnel too.")
                        }
                    }
                    .onChange(of: keepAnswering) { _, on in LoopbackVPN.keepAnswering = on }
                    .padding(16)
                    .cardSurface(radius: 18)

                    Text("Only \(LoopbackVPN.targetIP) goes through the tunnel. AltLoad answers it on this iPhone, so your browsing and DNS never pass through it and nothing leaves your phone.")
                        .font(.footnote)
                        .foregroundStyle(Aurora.secondaryText)
                }
                .padding(20)
            }
            .background(AppBackground())
            .navigationTitle("VPN Options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Aurora.secondaryText)
    }

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $usesShortcut) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Let AltLoad switch it on").font(.body.weight(.semibold))
                    note("Needs a one-action shortcut. iOS doesn't let one app switch on another app's VPN any other way.")
                }
            }
            .onChange(of: usesShortcut) { _, on in
                LoopbackVPN.usesShortcut = on
                if on { showShortcutSteps = true }
            }
            DisclosureGroup(isExpanded: $showShortcutSteps) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open Shortcuts and tap +.")
                    Text("2. Add the Set VPN action.")
                    Text("3. Set it to Connect, and pick AltLoad.")
                    Text("4. Name the shortcut \(LoopbackVPN.shortcutName).")
                }
                .font(.subheadline)
                .foregroundStyle(Aurora.secondaryText)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text("How to make it").font(.subheadline.weight(.medium))
            }
        }
        .padding(16)
        .cardSurface(radius: 18)
    }
}

#Preview {
    VPNGuideView().auroraTheme()
}
