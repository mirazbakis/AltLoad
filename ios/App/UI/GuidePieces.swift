import AVFAudio
import SwiftUI

// What the step-by-step guides (first launch and VPN) are drawn with.

/// A step's few big words and its one short explanation.
struct GuideWords: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(Aurora.frost)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.title3)
                .foregroundStyle(Aurora.frost.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
    }
}

/// The quiet second choice under a guide's main button.
struct QuietButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Aurora.sky)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The finger that shows where to tap. It presses over and over, or stays still with
/// Reduce Motion on.
struct TapFinger: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var pressed = false
    var body: some View {
        Image(systemName: "hand.point.up.left.fill")
            .flipsForRightToLeftLayoutDirection(true)
            .font(.system(size: 38))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 6, y: 3)
            .scaleEffect(pressed ? 0.84 : 1, anchor: .topLeading)
            .onAppear {
                guard !still else { return }
                withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pressed = true }
            }
    }
}

extension View {
    /// The panel a picture is drawn on.
    func pictureFrame() -> some View {
        padding(20)
            .frame(maxWidth: 320)
            .background(Aurora.frost.opacity(0.06), in: .rect(cornerRadius: 28, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Aurora.hairline, lineWidth: 1) }
    }
}

/// The big check mark at the end of a guide.
struct DonePicture: View {
    @State private var shown = false
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 130))
            .foregroundStyle(.white, Aurora.success)
            .scaleEffect(shown ? 1 : 0.6)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.4)) { shown = true } }
            .sensoryFeedback(.success, trigger: shown)
    }
}

/// Reads a step out loud, for anyone who can't read it yet.
@MainActor
final class StepReader: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false
    private let voice = AVSpeechSynthesizer()

    override init() {
        super.init()
        voice.delegate = self
    }

    func toggle(_ text: String) {
        if isSpeaking { stop(); return }
        let words = AVSpeechUtterance(string: text)
        words.voice = AVSpeechSynthesisVoice(language: Bundle.main.preferredLocalizations.first ?? "en")
        words.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        isSpeaking = true
        voice.speak(words)
    }

    func stop() {
        voice.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
