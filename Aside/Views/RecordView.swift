import SwiftData
import SwiftUI

/// Full-screen recorder. Recording starts as soon as it appears.
struct RecordView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @State private var session = RecordingSession()
    private var recorder: Recorder { session.recorder }
    @State private var problem: String?
    @State private var confirmingDiscard = false

    private var isPaused: Bool { recorder.state == .paused }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            if let error = session.saveError {
                ContentUnavailableView {
                    Label("Couldn’t save recording", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try again") { session.save() }
                }
            } else if let problem {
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
                VStack(spacing: 16) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(isPaused ? Color.journalMuted : Color.record)
                            .frame(width: 8, height: 8)
                        Text(isPaused ? "Paused" : "Recording")
                            .font(.journalLabel)
                            .foregroundStyle(Color.journalMuted)
                    }
                    Text(formatTime(recorder.elapsed))
                        .font(.journalTitle(72, relativeTo: .largeTitle))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.38)
                        .contentTransition(.numericText())
                        .padding(.horizontal, 20)
                    LiveWaveform(recorder: recorder)
                        .frame(height: 184)
                        .opacity(isPaused ? 0.56 : 1)
                }
            }
            Spacer()
            if problem == nil && session.saveError == nil && recorder.state != .idle {
                controls
            }
        }
        .padding(.bottom, 28)
        .safeAreaInset(edge: .top) {
            AsideWordmark().padding(.top, 14)
        }
        .background(Color.paper.ignoresSafeArea())
        .interactiveDismissDisabled()
        .sensoryFeedback(.selection, trigger: isPaused)
        .animation(.spring(response: 0.3, dampingFraction: 1), value: isPaused)
        .task {
            do {
                try await session.start(in: context)
            } catch {
                problem = error.localizedDescription
            }
        }
        .onChange(of: session.finished, initial: true) { _, finished in
            if finished { dismiss() }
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
            InkAction(title: "Save") {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } action: {
                Task { await session.perform(.stop) }
            }
            .accessibilityLabel("Finish and save")
            Spacer()
            ControlButton(title: isPaused ? "Resume" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill") {
                let action: RecordingAction = isPaused ? .resume : .pause
                Task { await session.perform(action) }
            }
        }
        .padding(.horizontal, 24)
    }

    private func discard() {
        Task { await session.discard() }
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
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(Color.primary)
                .frame(width: 56, height: 56)
                .background(Color.wash, in: Circle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(title)
    }
}

/// Let syllables move through the ribbon as the microphone levels arrive.
struct LiveWaveform: View {
    let recorder: Recorder
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motionStart = Date.now

    var body: some View {
        let sampledAt = recorder.lastSampleAt
        let levels = recorder.recentLevels(VoiceEnvelope.history)
        let envelope = VoiceEnvelope(levels: levels)
        let recording = recorder.state == .recording
        let animate = recording && !reduceMotion && !envelope.isSilent
        TimelineView(.animation(paused: !animate)) { timeline in
            let phase = animate ? Self.phase(after: timeline.date.timeIntervalSince(sampledAt)) : 1
            let time = recording ? timeline.date.timeIntervalSince(motionStart) : recorder.elapsed
            VoiceRibbon(envelope: envelope, phase: phase, time: reduceMotion ? 0 : time)
        }
        .onChange(of: recording, initial: true) { _, active in
            if active { motionStart = Date.now.addingTimeInterval(-recorder.elapsed) }
        }
        .accessibilityHidden(true)
    }

    static func phase(after seconds: TimeInterval) -> Double {
        min(1, max(0, seconds / AudioAnalysis.frame))
    }
}

/// Smooth only the display. Recording, saved waveform and transcription keep the original audio.
struct VoiceEnvelope {
    // Weight the onset more heavily and let the tail fade over the next few 50 ms readings.
    private static let weights = [0.32, 0.30, 0.18, 0.105, 0.06, 0.03, 0.005]
    // At 50 ms per reading, the left edge trails the right by 300 ms.
    private static let travel = 6
    static let history = weights.count + travel + 3
    private let samples: [Double]
    var isSilent: Bool { samples.allSatisfy { $0 == 0 } }

    init(levels: [Float]) {
        let floor = AudioAnalysis.normalise(db: -40)
        let peak = AudioAnalysis.normalise(db: -17)
        // Require two consecutive readings. A single click cannot open the gate.
        let strength = zip(levels.reversed(), levels.dropLast().reversed()).map { a, b in
            let x = Double(min(1, max(0, (min(a, b) - floor) / (peak - floor))))
            return x * x * (3 - 2 * x)
        }
        func filtered(_ offset: Int) -> Double {
            zip(Self.weights, strength.dropFirst(offset)).reduce(0) { $0 + $1.0 * $1.1 }
        }
        samples = (0...(Self.travel + 2)).map(filtered)
    }

    /// Interpolate in both space and time. At a meter tick each sample moves one
    /// slot into the past, leaving the height and slope at every position continuous.
    func amplitude(at phase: Double, x: Double = 1) -> Double {
        let age = Double(Self.travel) * (1 - x) + (1 - phase)
        let index = min(Self.travel, Int(age))
        let f = age - Double(index)
        let g = 1 - f
        let center = samples[index + 1]
        return center + 0.5 * (f * f * (samples[index + 2] - center) + g * g * (samples[index] - center))
    }
}

private struct VoiceRibbon: View {
    let envelope: VoiceEnvelope
    let phase: Double
    let time: TimeInterval

    var body: some View {
        Canvas { context, size in
            let recent = envelope.amplitude(at: phase)
            let middle = envelope.amplitude(at: phase, x: 0.5)
            let past = envelope.amplitude(at: phase, x: 0)
            let phrase = 0.45 * recent + 0.40 * middle + 0.15 * past
            // Fade into a single hairline instead of stacking all the strands at zero.
            let blend = min(1, phrase / 0.10)
            if blend < 1 {
                let line = CGRect(x: 0, y: size.height / 2 - 0.5, width: size.width, height: 1)
                context.fill(Path(line), with: .color(.primary.opacity(0.45 * (1 - blend))))
                if blend == 0 { return }
            }

            let count = max(1, Int(size.width / 2))
            let colors: [Color] = [0.18, 0.95, 0.48, 1, 0.22].map { Color.primary.opacity($0) }
            let ink = GraphicsContext.Shading.linearGradient(
                Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
            // Scale horizontal travel independently of the microphone timing.
            let flowTime = time * 1.344
            // Keep a little of the surrounding phrase under each local peak.
            let samples = (0...count).map { index in
                let x = Double(index) / Double(count)
                let local = envelope.amplitude(at: phase, x: x)
                let amplitude = 0.62 * local + 0.38 * phrase
                let lead = x * 7.4 + flowTime * 4.1 + 0.38 * phrase
                let counter = x * 12.2 - flowTime * 1.25
                let width = 0.12 + 0.08 * cos(lead - 0.8 + 0.85 * (local - phrase))
                return (x: x * size.width, lead: lead, counter: counter, width: width, amplitude: amplitude)
            }
            var points = [CGPoint](repeating: .zero, count: samples.count)
            for i in 0...26 {
                let strand = Double(i) / 13 - 1
                for index in samples.indices {
                    let sample = samples[index]
                    let bend = sin(sample.lead + strand * 0.84) + 0.32 * sin(sample.counter + strand * 0.75)
                    let y = sample.amplitude * (0.19 * bend + strand * sample.width)
                    points[index] = CGPoint(x: sample.x, y: (0.5 + y) * size.height)
                }
                var path = Path()
                path.addLines(points)
                context.opacity = blend * (0.22 + 0.54 * pow(abs(strand), 3))
                context.stroke(path, with: ink, lineWidth: 0.7)
            }
        }
        .clipped()
    }
}
