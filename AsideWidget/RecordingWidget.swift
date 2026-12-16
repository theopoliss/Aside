import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RecordingWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingAttributes.self) { context in
            RecordingControls(context: context)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .activityBackgroundTint(.black.opacity(0.88))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    RecordingControls(context: context)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                }
            } compactLeading: {
                RecordingIndicator(state: context.state)
            } compactTrailing: {
                RecordingTimer(state: context.state)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .multilineTextAlignment(.trailing)
                    .frame(width: 57)
                    .foregroundStyle(context.state.pausedAt == nil ? .red : .white)
            } minimal: {
                RecordingIndicator(state: context.state)
            }
            .keylineTint(.red)
        }
    }
}

private struct RecordingIndicator: View {
    let state: RecordingAttributes.ContentState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        if state.pausedAt != nil {
            Image(systemName: "pause.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .accessibilityLabel("Recording paused")
        } else {
            HStack(spacing: 1.5) {
                ForEach(state.meter.bars.indices, id: \.self) { index in
                    Capsule()
                        .frame(width: 2.25, height: 3 + CGFloat(state.meter.bars[index]))
                }
            }
            .frame(height: 18)
            .foregroundStyle(.red)
            .animation(reduceMotion || dimmed ? nil : .easeInOut(duration: 0.22), value: state.meter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Recording")
        }
    }
}

private struct RecordingTimer: View {
    let state: RecordingAttributes.ContentState

    var body: some View {
        Text(timerInterval: state.start ... .distantFuture, pauseTime: state.pausedAt, countsDown: false)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

private struct RecordingControls: View {
    let context: ActivityViewContext<RecordingAttributes>
    private var paused: Bool { context.state.pausedAt != nil }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Circle().fill(paused ? .gray : .red).frame(width: 8, height: 8)
                    Text(paused ? "Paused" : "Recording")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                RecordingTimer(state: context.state)
                    .font(.system(.largeTitle, design: .rounded, weight: .medium))
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(intent: intent(paused ? .resume : .pause)) {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .font(.title3)
                    .frame(width: 52, height: 52)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .accessibilityLabel(paused ? "Resume recording" : "Pause recording")
            Button(intent: intent(.stop)) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(.red)
                    .frame(width: 21, height: 21)
                    .frame(width: 52, height: 52)
                    .overlay(Circle().strokeBorder(.white.opacity(0.45), lineWidth: 3))
                    .contentShape(Circle())
            }
            .accessibilityLabel("Finish and save")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func intent(_ action: RecordingAction) -> RecordingControlIntent {
        RecordingControlIntent(action, sessionID: context.attributes.sessionID)
    }
}
