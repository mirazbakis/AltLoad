import SwiftUI

/// What to do first, right after the welcome screen: check where this copy came from,
/// pair, turn on the VPN, then pick an app. One thing per screen, and everything after
/// the first question can wait.
struct OnboardingView: View {
    let onFinish: () -> Void

    enum Step: Int, CaseIterable { case source, pair, vpn, ready }

    /// Kept, so coming back from Settings or the App Store lands on the same step.
    @AppStorage("onboarding.step") private var savedStep = 0
    @ObservedObject private var pairings = PairingStore.shared
    @StateObject private var reader = StepReader()
    @State private var showWarning = false
    @State private var showPair = false
    @State private var showVPN = false

    private var step: Step { Step(rawValue: savedStep) ?? .source }

    var body: some View {
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(spacing: 26) {
                    picture
                        .frame(maxWidth: .infinity, minHeight: 250)
                        .accessibilityHidden(true)
                    GuideWords(title: title, detail: detail)
                }
                .id(step)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 6) { buttons }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: 520)
        }
        .background(AppBackground())
        .sheet(isPresented: $showWarning) {
            UnofficialCopyView { go(.pair) }
                .auroraTheme()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showPair) {
            NavigationStack {
                PairView()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { showPair = false } } }
            }
            .auroraTheme()
            .presentationBackground(Aurora.night)
        }
        .sheet(isPresented: $showVPN) {
            VPNGuideView { go(.ready) }.auroraTheme()
        }
        .onChange(of: pairings.selfPairing != nil) { _, paired in
            guard paired, step == .pair else { return }
            Task { @MainActor in
                // Long enough to see that pairing worked.
                try? await Task.sleep(for: .seconds(1.5))
                showPair = false
                go(.vpn)
            }
        }
        .onDisappear { reader.stop() }
    }

    /// Steps that are already done are passed over.
    private func go(_ next: Step) {
        var next = next
        if next == .pair, pairings.selfPairing != nil { next = .vpn }
        if next == .vpn, LoopbackVPN.isActive { next = .ready }
        reader.stop()
        withAnimation(.spring(duration: 0.4)) { savedStep = next.rawValue }
    }

    private var allSet: Bool { pairings.selfPairing != nil && LoopbackVPN.isActive }

    /// Green only for what's really done, not for a step that was skipped.
    private func color(for item: Step) -> Color {
        if item == step { return item == .ready && allSet ? Aurora.success : Aurora.accent }
        let done = switch item {
        case .source: step != .source
        case .pair: pairings.selfPairing != nil
        case .vpn: LoopbackVPN.isActive
        case .ready: false
        }
        return done ? Aurora.success : Aurora.frost.opacity(0.15)
    }

    // MARK: - Words

    private var title: String {
        switch step {
        case .source: String(localized: "Did you get AltLoad from altload.org?")
        case .pair: String(localized: "Pair your iPhone")
        case .vpn: String(localized: "Turn on the VPN")
        case .ready: allSet ? String(localized: "You're ready!") : String(localized: "Almost ready!")
        }
    }

    private var detail: String {
        switch step {
        case .source: String(localized: "That's where the real AltLoad lives.")
        case .pair: String(localized: "This lets AltLoad put apps on it. You only do it once.")
        case .vpn: String(localized: "AltLoad needs it to reach your iPhone. We'll show you how, one step at a time.")
        case .ready: allSet
            ? String(localized: "Pick an app, tap the blue button and sign in with your Apple ID.")
            : String(localized: "You skipped a step. You'll find it under Setup on the next screen, and it has to be done before you can install.")
        }
    }

    // MARK: - Pieces

    private var top: some View {
        HStack {
            Button { reader.toggle("\(title) \(detail)") } label: {
                Image(systemName: reader.isSpeaking ? "speaker.wave.2.fill" : "speaker.wave.2")
                    .font(.system(size: 19))
                    .foregroundStyle(Aurora.sky)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Read aloud"))
            Spacer()
            HStack(spacing: 8) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(color(for: item))
                        .frame(height: 5)
                }
            }
            .frame(maxWidth: 180)
            .accessibilityElement()
            .accessibilityLabel(String(localized: "Step \(step.rawValue + 1) of 4"))
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var picture: some View {
        switch step {
        case .source:
            VStack(spacing: 18) {
                AltLoadMark(size: 110)
                Label { Text(verbatim: "altload.org") } icon: { Image(systemName: "globe") }
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Aurora.frost)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Aurora.frost.opacity(0.08), in: .capsule)
            }
        case .pair:
            HStack(spacing: 16) {
                AltLoadMark(size: 72)
                Image(systemName: "link").font(.system(size: 28, weight: .bold)).foregroundStyle(Aurora.success)
                Image(systemName: "iphone.gen3").font(.system(size: 78, weight: .light)).foregroundStyle(Aurora.frost)
            }
        case .vpn:
            Image(systemName: "network.badge.shield.half.filled")
                .font(.system(size: 110, weight: .light))
                .foregroundStyle(Aurora.sky)
        case .ready:
            if allSet {
                DonePicture()
            } else {
                Image(systemName: "checklist")
                    .font(.system(size: 100, weight: .light))
                    .foregroundStyle(Aurora.sky)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch step {
        case .source:
            GlassActionButton(title: "Yes", systemImage: "checkmark", prominent: true) { go(.pair) }
            QuietButton(title: "No, or I'm not sure") { showWarning = true }
        case .pair:
            GlassActionButton(title: "Pair", systemImage: "link", prominent: true) { showPair = true }
            QuietButton(title: "Later") { go(.vpn) }
        case .vpn:
            GlassActionButton(title: "Show Me How", systemImage: "arrow.forward", prominent: true) { showVPN = true }
            QuietButton(title: "Later") { go(.ready) }
        case .ready:
            GlassActionButton(title: allSet ? "Pick an App" : "Go to AltLoad", systemImage: allSet ? "arrow.down.app.fill" : "arrow.forward", prominent: true, action: onFinish)
        }
    }
}

/// For a copy that came from somewhere else. It advises a clean install and can be closed.
private struct UnofficialCopyView: View {
    let onContinue: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 26) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 92))
                            .foregroundStyle(Aurora.ember)
                            .frame(minHeight: 190)
                            .accessibilityHidden(true)
                        GuideWords(title: String(localized: "Get the real AltLoad"),
                                   detail: String(localized: "Someone may have changed this copy, and you sign in with your Apple ID here. Delete this app, then install AltLoad from altload.org."))
                        Text("AltLoad's own GitHub page is fine too.")
                            .font(.subheadline)
                            .foregroundStyle(Aurora.secondaryText)
                    }
                    .padding(24)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                VStack(spacing: 6) {
                    GlassActionButton(title: "Open altload.org", systemImage: "safari", prominent: true) {
                        openURL(UpdateChecker.downloadPage)
                    }
                    QuietButton(title: "Continue Anyway") {
                        dismiss()
                        onContinue()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: 520)
            }
            .background(AppBackground())
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
        }
    }
}

#Preview {
    OnboardingView {}
        .auroraTheme()
}
