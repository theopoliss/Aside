import SwiftData
import SwiftUI

/// Full-screen recorder. Recording starts as soon as it appears.
struct RecordView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @State private var recorder = Recorder()
    @State private var problem: String?
    @State private var confirmingDiscard = false

    private var isPaused: Bool { recorder.state == .paused }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            if let problem {
                ContentUnavailableView {
                    Label("Can't record", systemImage: "mic.slash")
                } description: {
                    Text(problem)
                } actions: {
                    if recorder.permissionDenied, let settings = URL(string: UIApplication.openSettingsURLString) {
                        Button("Open Settings") { openURL(settings) }
                    }
                    Button("Close") { dismiss() }
                }
            } else {
                VStack(spacing: 10) {
                    Text(formatTime(recorder.elapsed))
                        .font(.system(size: 80, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    HStack(spacing: 8) {
                        Circle()
                            .fill(isPaused ? Color.secondary : Color.record)
                            .frame(width: 8, height: 8)
                        Text(isPaused ? "Paused" : "Recording")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    LiveWaveform(levels: recorder.levels)
                        .frame(height: 88)
                        .opacity(isPaused ? 0.3 : 1)
                        .padding(.top, 36)
                }
            }
            Spacer()
            if problem == nil {
                controls
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 28)
        .interactiveDismissDisabled()
        .sensoryFeedback(.selection, trigger: isPaused)
        .animation(.spring(response: 0.3, dampingFraction: 1), value: isPaused)
        .task {
            do {
                try await recorder.start()
            } catch {
                problem = error.localizedDescription
            }
        }
        .confirmationDialog("Discard this recording?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { discard() }
        }
    }

    private var controls: some View {
        HStack(alignment: .center) {
            ControlButton(title: "Discard", systemImage: "trash") {
                if recorder.elapsed > 3 { confirmingDiscard = true } else { discard() }
            }
            Spacer()
            // The Voice Memos stop button: a red square inside a ring.
            Button(action: save) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.record)
                    .frame(width: 30, height: 30)
                    .frame(width: 84, height: 84)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.22), lineWidth: 4))
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("Finish and save")
            Spacer()
            ControlButton(title: isPaused ? "Resume" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill") {
                if isPaused { recorder.resume() } else { recorder.pause() }
            }
        }
    }

    private func save() {
        guard let recording = recorder.stop() else { return dismiss() }
        guard recording.duration >= 1 else {
            try? FileManager.default.removeItem(at: Recordings.url(for: recording.fileName))
            return dismiss()
        }
        let entry = Entry(fileName: recording.fileName, duration: recording.duration, waveform: recording.waveform)
        context.insert(entry)
        try? context.save()
        Pipeline.start(entry, in: context)
        dismiss()
    }

    private func discard() {
        recorder.discard()
        dismiss()
    }
}

private struct ControlButton: View {
    let title: String
    let systemImage: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(Color.primary)
                .frame(width: 56, height: 56)
                .background(Color(.secondarySystemFill), in: Circle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(title)
    }
}

/// The most recent levels as bars, newest at the trailing edge.
struct LiveWaveform: View {
    let levels: [Float]

    var body: some View {
        Canvas { context, size in
            let barWidth: CGFloat = 3
            let gap: CGFloat = 3
            let capacity = Int(size.width / (barWidth + gap))
            let recent = levels.suffix(capacity)
            var x = size.width - CGFloat(recent.count) * (barWidth + gap)
            for level in recent {
                let height = max(3, CGFloat(level) * size.height)
                let bar = CGRect(x: x, y: (size.height - height) / 2, width: barWidth, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: barWidth / 2), with: .color(.primary))
                x += barWidth + gap
            }
        }
        .accessibilityHidden(true)
    }
}
