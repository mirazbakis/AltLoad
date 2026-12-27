import ActivityKit
import SwiftUI
import WidgetKit

/// An install in the Dynamic Island and on the Lock Screen.
struct InstallLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: InstallActivityAttributes.self) { context in
            HStack(spacing: 14) {
                Ring(state: context.state, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: context.attributes.appName).font(.headline).foregroundStyle(.white)
                    Text(verbatim: context.state.text).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .activityBackgroundTint(Palette.night.opacity(0.85))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Ring(state: context.state, size: 40).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.center) {
                    Text(verbatim: context.attributes.appName).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(verbatim: context.state.text)
                        .font(.subheadline)
                        .foregroundStyle(context.state.status == .needsYou ? Palette.sky : .secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            } compactLeading: {
                Ring(state: context.state, size: 20)
            } compactTrailing: {
                if context.state.status == .working {
                    Text(context.state.progress, format: .percent.precision(.fractionLength(0))).font(.caption2.monospacedDigit())
                } else {
                    Image(systemName: context.state.status.symbol).foregroundStyle(context.state.status.tint)
                }
            } minimal: {
                Ring(state: context.state, size: 20)
            }
            .keylineTint(Palette.accent)
        }
    }
}

/// The progress as a ring, with a sign inside once it's over or waits for the user.
private struct Ring: View {
    let state: InstallActivityAttributes.ContentState
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: size * 0.11)
            Circle().trim(from: 0, to: max(0.02, state.progress))
                .stroke(state.status.tint, style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: state.status.symbol).font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(state.status.tint)
        }
        .padding(size * 0.06)
        .frame(width: size, height: size)
    }
}

private extension InstallActivityAttributes.ContentState.Status {
    var symbol: String {
        switch self {
        case .working: "arrow.down"
        case .needsYou: "hand.tap.fill"
        case .done: "checkmark"
        case .failed: "xmark"
        }
    }
    var tint: Color {
        switch self {
        case .working, .needsYou: Palette.accent
        case .done: Palette.success
        case .failed: Palette.danger
        }
    }
}
