import SwiftUI

/// Shown in a beta build once the full release it led up to is out.
struct BetaThanksView: View {
    let version: String
    /// true: open the install page. false: later.
    let done: (Bool) -> Void

    @State private var shown = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 28) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(Aurora.accent.opacity(0.18))
                        .frame(width: 150, height: 150)
                        .scaleEffect(shown ? 1 : 0.6)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 64, weight: .semibold))
                        .foregroundStyle(Aurora.accent)
                        .symbolEffect(.bounce, value: shown)
                }
                VStack(spacing: 12) {
                    Text("Thanks for testing AltLoad")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Aurora.frost)
                        .multilineTextAlignment(.center)
                    Text("AltLoad \(version) is out, with everything you helped test. This beta won't get any more fixes, so switch to the full version when you have a minute. Your apps and settings stay.")
                        .font(.body)
                        .foregroundStyle(Aurora.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .opacity(shown ? 1 : 0)
                Spacer()
                VStack(spacing: 12) {
                    GlassActionButton(title: "Get AltLoad \(version)", systemImage: "arrow.down.circle.fill", prominent: true) {
                        done(true)
                    }
                    GlassActionButton(title: "Later") { done(false) }
                }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 28)
            .padding(.bottom, 20)
        }
        .onAppear {
            withAnimation(.spring(duration: 0.6)) { shown = true }
        }
    }
}
