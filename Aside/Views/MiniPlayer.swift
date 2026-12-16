import SwiftUI

/// Responds on touch-down, so a press is felt before the finger lifts.
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 1), value: configuration.isPressed)
    }
}

extension View {
    /// The surface for floating chrome: Liquid Glass where the system has it, material elsewhere.
    @ViewBuilder
    func chromeSurface(_ shape: some Shape) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.tint(Color.paper.opacity(0.78)), in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.10), radius: 14, y: 5)
        }
    }

    func miniPlayerInset<Controls: View>(@ViewBuilder controls: () -> Controls = { EmptyView() }) -> some View {
        modifier(MiniPlayerInset(controls: controls()))
    }
}

private struct MiniPlayerInset<Controls: View>: ViewModifier {
    let controls: Controls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(Player.self) private var player
    @State private var opened: Entry?

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Animate only the controls. Animating the surrounding list also animates
                // its scroll edge and can expose an opaque rectangle behind the glass.
                VStack(spacing: 0) {
                    controls
                    if let playing = player.miniPlayerEntry {
                        MiniPlayer { opened = playing }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .transition(.scale(scale: 0.01, anchor: .bottom))
                    }
                }
                .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: player.miniPlayerEntry != nil)
            }
            .sheet(item: $opened) { entry in
                NavigationStack {
                    EntryDetailView(entry: entry)
                        .journalDestinations()
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Done") { opened = nil }
                            }
                        }
                }
            }
    }
}

/// Softens the content scrolling beneath the floating chrome, so text does not show sharply
/// through it. Liquid Glass does this job itself, so the fade is only for the material fallback.
struct ScrollEdgeFade: View {
    var body: some View {
        if #unavailable(iOS 26) {
            Rectangle()
                .fill(.regularMaterial)
                .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }
}

private struct MiniPlayer: View {
    var open: () -> Void
    @Environment(Player.self) private var player

    var body: some View {
        HStack(spacing: 4) {
            Button {
                player.toggle()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            VStack(alignment: .leading, spacing: 1) {
                Text(player.title)
                    .font(.journalLabel)
                    .lineLimit(1)
                Text("\(formatTime(player.currentTime)) of \(formatTime(player.duration))")
                    .font(.journalMeta.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: open)

            Button("Close player", systemImage: "xmark") {
                player.stop()
            }
            .labelStyle(.iconOnly)
            .font(.footnote.weight(.bold))
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 6)
        .frame(minHeight: 56)
        .chromeSurface(Capsule())
    }
}
