import SwiftData
import SwiftUI

struct EntryDetailView: View {
    let entry: Entry
    var startAt: Double?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Player.self) private var player
    @State private var segments: [Segment] = []
    @State private var hasStarted = false
    @State private var isRenaming = false
    @State private var draftTitle = ""
    @State private var showPlan = false
    @State private var confirmingDelete = false

    var body: some View {
        // The view can outlive its entry for a moment while the screen animates away after a delete.
        if entry.modelContext == nil || entry.isDeleted {
            Color.clear
        } else {
            content
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                status
                    .sheet(isPresented: $showPlan, onDismiss: { Pipeline.resumeUnfinished(in: context) }) {
                        SettingsView()
                    }
                if !entry.highlights.isEmpty {
                    DetailSection("Highlights") {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(entry.highlights.sorted { ($0.start ?? .infinity) < ($1.start ?? .infinity) }) { highlight in
                                HighlightRow(highlight: highlight) {
                                    player.play(entry, from: highlight.start)
                                }
                            }
                        }
                    }
                }
                if !entry.transcript.isEmpty {
                    DetailSection("Transcript") {
                        TranscriptView(entry: entry, segments: segments)
                            .font(.journalBody)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 4)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The player sits outside the scroll view so that scrubbing never competes with scrolling.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PlayerBar(entry: entry)
        }
        .background(Color.paper)
        .toolbarBackground(Color.paper, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .alert("Rename Entry", isPresented: $isRenaming) {
            TextField("Title", text: $draftTitle)
            Button("Save") { entry.title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
            Button("Cancel", role: .cancel) {}
        }
        .onAppear {
            player.visibleDetailID = entry.id
            segments = entry.segments
            guard !hasStarted else { return }
            hasStarted = true
            if let startAt {
                player.play(entry, from: startAt)
            }
        }
        .onDisappear {
            if player.visibleDetailID == entry.id { player.visibleDetailID = nil }
        }
        .onChange(of: entry.segmentsData) {
            segments = entry.segments
        }
    }

    /// Date, title, themes, then the summary as the lead paragraph.
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(entry.createdAt.formatted(date: .long, time: .shortened))
                Text(formatTime(entry.duration))
                    .monospacedDigit()
                    .foregroundStyle(Color.journalMuted)
            }
            .font(.journalMeta)
            .foregroundStyle(.secondary)
            Text(entry.displayTitle)
                .font(.journalTitle(34, relativeTo: .largeTitle))
                .tracking(-0.85)
                .lineSpacing(2)
            if !entry.themes.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(entry.themes.sorted { $0.name < $1.name }) { theme in
                        NavigationLink(value: theme) {
                            Text(theme.name)
                                .font(.journalLabel)
                                .foregroundStyle(Color.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.wash, in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    }
                }
            }
            if !entry.summary.isEmpty {
                Text(entry.summary)
                    .font(.journalBody)
                    .lineSpacing(4)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if entry.status != .ready && !Pipeline.processingEnabled && (!Launch.isDemo || entry.status == .local) {
            Text("Saved on this iPhone.")
                .foregroundStyle(.secondary)
            if !Launch.isDemo {
                Button("AI settings") { showPlan = true }
            }
        } else {
            switch entry.status {
            case .local:
                Button("Transcribe") { Pipeline.reprocess(entry, retranscribe: true, in: context) }
            case .transcribing, .analyzing:
                HStack(spacing: 10) {
                    ProgressView()
                    Text(entry.status == .transcribing ? "Transcribing your recording…" : "Writing the summary…")
                        .foregroundStyle(.secondary)
                }
            case .failed:
                VStack(alignment: .leading, spacing: 12) {
                    Text(entry.errorMessage ?? "Processing failed.").foregroundStyle(.secondary)
                    if Pipeline.processingEnabled {
                        Button("Try Again") { Pipeline.reprocess(entry, retranscribe: false, in: context) }
                        Button("View AI allowance") { showPlan = true }
                    }
                }
            case .ready:
                EmptyView()
            }
        }
    }

    private var menu: some View {
        Menu {
            Button("Rename", systemImage: "pencil") {
                draftTitle = entry.title
                isRenaming = true
            }
            ShareLink(item: entry.audioURL) {
                Label("Share Recording", systemImage: "square.and.arrow.up")
            }
            if !entry.isProcessing && entry.status != .local && Pipeline.processingEnabled {
                Button("Transcribe Again", systemImage: "arrow.clockwise") {
                    Pipeline.reprocess(entry, retranscribe: true, in: context)
                }
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                confirmingDelete = true
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        // Attached to the menu button so the confirmation appears beside it, where the tap was.
        .confirmationDialog("Delete this entry and its recording?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Entry", role: .destructive) {
                dismiss()
                entry.delete(from: context, player: player)
            }
        }
    }
}

private struct DetailSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.journalLabel)
                .foregroundStyle(Color.journalMuted)
            content
        }
    }
}

/// Tapping a highlighted quote plays from that moment.
private struct HighlightRow: View {
    let highlight: Highlight
    var play: () -> Void

    var body: some View {
        Button(action: play) {
            HStack(alignment: .top, spacing: 14) {
                Image("AsideMark")
                    .resizable().scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundStyle(Color.journalMuted)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(highlight.quote)
                        .font(.journalItalic(23))
                        .lineSpacing(3)
                        .multilineTextAlignment(.leading)
                    if let start = highlight.start {
                        Label(formatTime(start), systemImage: "play.fill")
                            .font(.journalMeta.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityHint("Plays from this moment")
    }
}

/// The transcript as tappable sentences. The one being spoken stays at full strength while the
/// rest dim, and tapping a sentence plays from it.
private struct TranscriptView: View {
    let entry: Entry
    let segments: [Segment]
    @Environment(Player.self) private var player

    var body: some View {
        if segments.isEmpty {
            Text(entry.transcript)
                .lineSpacing(4)
                .textSelection(.enabled)
        } else {
            let active = player.entry?.id == entry.id ? player.activeSegment : nil
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                    Text(segment.text)
                        .lineSpacing(4)
                        .foregroundStyle(active == nil || active == index ? .primary : .tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            player.play(entry, from: segment.start)
                        }
                }
            }
            .animation(.easeOut(duration: 0.2), value: active)
        }
    }
}
