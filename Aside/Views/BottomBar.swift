import SwiftUI

/// The floating bar on the three top-level screens: the tabs in a capsule that takes the available
/// width, with the record button beside it. The system tab bar is not used because its width
/// cannot be set; on iOS 26 and later `GlassTabStrip` gives the tabs the same glass and lens.
///
/// There is one of these, laid over the whole `TabView` by `RootView`, so that the lens can finish
/// settling after the screen beneath it has changed.
struct BottomBar: View {
    @Environment(Chrome.self) private var chrome
    @Environment(Player.self) private var player
    @State private var recordTaps = 0

    static let height: CGFloat = 60
    static let margin: CGFloat = 16

    var body: some View {
        HStack(spacing: 14) {
            tabs
                .frame(height: Self.height)

            Button {
                recordTaps += 1
                player.pause()
                chrome.isRecording = true
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: Self.height, height: Self.height)
                    .background(Color.record, in: Circle())
                    .shadow(color: Color.record.opacity(0.28), radius: 10, y: 4)
            }
            .buttonStyle(PressScale())
            .sensoryFeedback(.impact, trigger: recordTaps)
            .accessibilityLabel("Record a new entry")
        }
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 26, *) {
            @Bindable var chrome = chrome
            GlassTabStrip(selection: $chrome.tab)
        } else {
            TabStrip()
                .chromeSurface(Capsule())
        }
    }
}

/// The tabs before iOS 26, with a pill that marks the selected one. One gesture handles both taps
/// and drags: the pill goes to the finger on touch-down, follows it across the tabs, and the tab
/// under it is selected on release.
private struct TabStrip: View {
    @Environment(Chrome.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isTouching = false
    /// Where the finger is along the strip while it is being dragged, and the tab beneath it.
    @State private var dragX: CGFloat?
    @State private var dragTab: AppTab?

    private let tabs = AppTab.allCases
    private let inset: CGFloat = 4

    var body: some View {
        GeometryReader { geometry in
            let slot = max(0, geometry.size.width - inset * 2) / CGFloat(tabs.count)
            let highlighted = dragTab ?? chrome.tab
            let restX = inset + slot * (CGFloat(tabs.firstIndex(of: chrome.tab) ?? 0) + 0.5)
            let pillX = dragX.map { min(max($0, inset + slot / 2), geometry.size.width - inset - slot / 2) } ?? restX

            ZStack {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .frame(width: slot, height: geometry.size.height - inset * 2)
                    .scaleEffect(dragX != nil && !reduceMotion ? 1.06 : 1)
                    .position(x: pillX, y: geometry.size.height / 2)

                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        TabLabel(tab: tab, isSelected: tab == highlighted)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(tab.title)
                            .accessibilityAddTraits(tab == chrome.tab ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { chrome.tab = tab }
                    }
                }
                .padding(.horizontal, inset)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, state, _ in state = true }
                    .onChanged { value in
                        // A short spring, retargeted on every move: the pill glides to the finger
                        // on touch-down and then stays under it.
                        withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 1)) {
                            dragX = value.location.x
                            dragTab = tab(at: value.location.x, slot: slot)
                        }
                    }
                    .onEnded { value in
                        // The tab under the finger wins. Projecting the release velocity forward,
                        // as a sheet would, overshoots onto a tab the finger never reached.
                        let landing = tab(at: value.location.x, slot: slot)
                        withAnimation(.spring(response: 0.35, dampingFraction: reduceMotion ? 1 : 0.8)) {
                            chrome.tab = landing
                            dragX = nil
                            dragTab = nil
                        }
                    }
            )
            .onChange(of: isTouching) { _, touching in
                // The system took the touch away (an alert, a call): put the pill back.
                guard !touching, dragX != nil else { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 1)) {
                    dragX = nil
                    dragTab = nil
                }
            }
        }
    }

    private func tab(at x: CGFloat, slot: CGFloat) -> AppTab {
        guard slot > 0 else { return chrome.tab }
        let index = Int(((x - inset) / slot).rounded(.down))
        return tabs[min(max(index, 0), tabs.count - 1)]
    }
}

private struct TabLabel: View {
    let tab: AppTab
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: tab.symbol)
                .symbolVariant(isSelected ? .fill : .none)
                .font(.system(size: 19, weight: .medium))
                .frame(height: 22)
            Text(tab.title)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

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
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.10), radius: 14, y: 5)
        }
    }

    /// Gives a screen its bottom chrome, inside its navigation stack and after its own bottom
    /// insets (an inset placed around a stack does not reach its content). A top-level screen
    /// passes its tab and the number of screens pushed over it: room is kept for the tab bar, which
    /// hides while anything is pushed. Every screen gets the mini player when something is loaded.
    func bottomChrome(tab: AppTab? = nil, depth: Int = 0) -> some View {
        modifier(BottomChrome(tab: tab, depth: depth))
    }
}

private struct BottomChrome: ViewModifier {
    let tab: AppTab?
    let depth: Int

    @Environment(Chrome.self) private var chrome
    @Environment(Player.self) private var player
    @State private var opened: Entry?

    private var playing: Entry? {
        guard let entry = player.entry, player.visibleDetailID != entry.id else { return nil }
        return entry
    }

    func body(content: Content) -> some View {
        // The keyboard covers the tab bar, as it would a system one.
        let keepsRoomForTabs = tab != nil && !chrome.keyboardVisible
        content
            .toolbarVisibility(.hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if playing != nil || keepsRoomForTabs {
                    VStack(spacing: 10) {
                        if let playing {
                            MiniPlayer { opened = playing }
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        if keepsRoomForTabs {
                            // The bar itself is drawn by `RootView`, over this gap.
                            Color.clear.frame(height: BottomBar.height)
                        }
                    }
                    .padding(.horizontal, BottomBar.margin)
                    .padding(.top, 8)
                    .padding(.bottom, chrome.keyboardVisible ? 8 : chrome.barBottomPadding)
                    .background { ScrollEdgeFade() }
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 1), value: playing?.id)
            .onChange(of: depth, initial: true) {
                if let tab { chrome.depth[tab] = depth }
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

struct MiniPlayer: View {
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
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(formatTime(player.currentTime)) of \(formatTime(player.duration))")
                    .font(.caption.monospacedDigit())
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
        .frame(height: 56)
        .chromeSurface(Capsule())
    }
}
