import SwiftUI

/// The full player docked at the bottom of an entry: waveform scrubber, skip, play/pause, speed.
struct PlayerBar: View {
    let entry: Entry

    @Environment(Player.self) private var player
    @State private var samples: [Float] = []
    @State private var scrubTime: Double?
    @State private var resumeAfterScrub = false

    private var isCurrent: Bool { player.entry?.id == entry.id }
    private var duration: Double { isCurrent && player.duration > 0 ? player.duration : entry.duration }
    private var time: Double { scrubTime ?? (isCurrent ? player.currentTime : 0) }
    private var isPlaying: Bool { isCurrent && player.isPlaying }

    var body: some View {
        VStack(spacing: 6) {
            WaveformScrubber(samples: samples, progress: duration > 0 ? time / duration : 0) { fraction in
                if scrubTime == nil {
                    // Pause while dragging so the audio does not fight the finger.
                    guard player.load(entry) else { return }
                    resumeAfterScrub = player.isPlaying
                    player.pause()
                }
                scrubTime = fraction * duration
            } onEnded: { fraction in
                player.seek(to: fraction * duration)
                scrubTime = nil
                if resumeAfterScrub { player.play() }
            }
            .frame(height: 44)
            .sensoryFeedback(.selection, trigger: scrubTime != nil)

            HStack {
                Text(formatTime(time))
                Spacer()
                Text("-" + formatTime(max(0, duration - time)))
            }
            .font(.journalMeta.monospacedDigit())
            .foregroundStyle(.secondary)

            HStack(spacing: 0) {
                speedMenu
                Spacer()
                Button("Back 15 seconds", systemImage: "gobackward.15") { skip(-15) }
                    .font(.title2)
                    .frame(width: 56, height: 56)
                Button {
                    if isCurrent { player.toggle() } else { player.play(entry) }
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(Color.paper)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 52, height: 52)
                        .background(Color(.label), in: Circle())
                        .padding(.horizontal, 10)
                }
                .accessibilityLabel(isPlaying ? "Pause" : "Play")
                Button("Forward 15 seconds", systemImage: "goforward.15") { skip(15) }
                    .font(.title2)
                    .frame(width: 56, height: 56)
                Spacer()
                // Balances the speed menu so the transport stays centred.
                speedMenu.hidden().accessibilityHidden(true)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(PressScale())
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .background(Color.paper)
        .overlay(alignment: .top) { Divider() }
        .sensoryFeedback(.selection, trigger: isPlaying)
        .onAppear { samples = entry.waveform }
        .onChange(of: entry.waveformData) { samples = entry.waveform }
    }

    private var speedMenu: some View {
        Menu {
            ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { rate in
                Button {
                    player.setRate(rate)
                } label: {
                    if rate == player.rate {
                        Label(speedLabel(rate), systemImage: "checkmark")
                    } else {
                        Text(speedLabel(rate))
                    }
                }
            }
        } label: {
            Text(speedLabel(player.rate))
                .font(.journalLabel.monospacedDigit())
                .foregroundStyle(.primary)
                .frame(width: 52, height: 32)
                .background(Color.wash, in: Capsule())
                .frame(minHeight: 44)
        }
        .accessibilityLabel("Playback speed")
    }

    private func speedLabel(_ rate: Float) -> String {
        rate.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }

    private func skip(_ seconds: Double) {
        guard player.load(entry) else { return }
        player.skip(seconds)
    }
}

/// A waveform that doubles as the scrub bar. Reports positions as a fraction of the width.
struct WaveformScrubber: View {
    let samples: [Float]
    let progress: Double
    var onChanged: (Double) -> Void
    var onEnded: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let played = Color.primary
                let unplayed = Color.primary.opacity(0.2)
                guard !samples.isEmpty else {
                    // No waveform recorded: a plain track.
                    let track = CGRect(x: 0, y: size.height / 2 - 2, width: size.width, height: 4)
                    context.fill(Path(roundedRect: track, cornerRadius: 2), with: .color(unplayed))
                    let done = CGRect(x: 0, y: size.height / 2 - 2, width: size.width * progress, height: 4)
                    context.fill(Path(roundedRect: done, cornerRadius: 2), with: .color(played))
                    return
                }
                let step = size.width / CGFloat(samples.count)
                let barWidth = max(1.5, step * 0.55)
                for (index, sample) in samples.enumerated() {
                    let height = max(3, CGFloat(sample) * size.height)
                    let bar = CGRect(x: CGFloat(index) * step + (step - barWidth) / 2, y: (size.height - height) / 2, width: barWidth, height: height)
                    let isPlayed = (Double(index) + 0.5) / Double(samples.count) <= progress
                    context.fill(Path(roundedRect: bar, cornerRadius: barWidth / 2), with: .color(isPlayed ? played : unplayed))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onChanged(fraction(at: $0.location.x, in: geometry.size.width)) }
                    .onEnded { onEnded(fraction(at: $0.location.x, in: geometry.size.width)) }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int(progress * 100)) percent")
    }

    private func fraction(at x: CGFloat, in width: CGFloat) -> Double {
        width > 0 ? min(1, max(0, x / width)) : 0
    }
}
