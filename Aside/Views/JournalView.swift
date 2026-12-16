import SwiftData
import SwiftUI

struct JournalView: View {
    @Environment(\.modelContext) private var context
    @Environment(Player.self) private var player
    @Query(sort: \Entry.createdAt, order: .reverse) private var entries: [Entry]
    @State private var path = NavigationPath()
    @State private var search = ""
    @State private var isSearching = false
    @State private var isRecording = Launch.has("-record")
    @State private var showingSettings = false
    @State private var hasAPIKey = AppConfig.hasAPIKey || Launch.isDemo
    @State private var pendingDelete: Entry?
    @State private var revealedID: UUID?

    private var filtered: [Entry] {
        search.isEmpty ? entries : entries.filter { $0.matches(search) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !hasAPIKey {
                    Section {
                        Button {
                            showingSettings = true
                        } label: {
                            Label("Add your OpenAI key to transcribe entries", systemImage: "key")
                                .font(.journalSummary)
                        }
                    }
                    .listRowBackground(Color.paper)
                }
                ForEach(filtered) { entry in
                    JournalEntryRow(entry: entry, revealedID: $revealedID) {
                        path.append(EntryLink(entry: entry))
                    } requestDelete: {
                        pendingDelete = entry
                    }
                }
            }
            .journalList()
            .contentMargins(.top, 0, for: .scrollContent)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { revealedID = nil }
            }
            .onChange(of: isSearching) { revealedID = nil }
            .onDisappear { revealedID = nil }
            .overlay {
                if entries.isEmpty {
                    VStack(spacing: 12) {
                        Image("AsideMark").accessibilityHidden(true)
                        Text("What’s on your mind?")
                            .font(.title2.weight(.semibold))
                        Text("Tap New entry to start recording.")
                            .font(.journalSummary)
                            .foregroundStyle(Color.journalMuted)
                    }
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .allowsHitTesting(false)
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .navigationTitle("Aside")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { AsideWordmark() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .journalDestinations()
            .miniPlayerInset {
                if !isSearching {
                    RecordButton { isRecording = true }
                        .padding(.bottom, player.miniPlayerEntry == nil ? 12 : 0)
                }
            }
            .onChange(of: isRecording, initial: true) { _, presented in
                player.setRecordingPresented(presented)
            }
            .fullScreenCover(isPresented: $isRecording) {
                RecordView()
            }
            // Pinned to the navigation bar: the default placement on newer systems is the bottom
            // edge, where the tab bar already is.
            .searchable(text: $search, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search")
            .sheet(isPresented: $showingSettings, onDismiss: {
                hasAPIKey = AppConfig.hasAPIKey || Launch.isDemo
                Pipeline.resumeUnfinished(in: context)
            }) {
                SettingsView()
            }
            .confirmationDialog("Delete this entry and its recording?", isPresented: .init(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ), titleVisibility: .visible) {
                Button("Delete Entry", role: .destructive) {
                    withAnimation(.smooth(duration: 0.25)) {
                        pendingDelete?.delete(from: context, player: player)
                    }
                    pendingDelete = nil
                }
            }
            .task {
                if Launch.has("-openEntry"), path.isEmpty, let first = entries.first(where: { $0.status == .ready }) {
                    path.append(EntryLink(entry: first))
                }
            }
        }
    }
}

private struct RecordButton: View {
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        InkAction(title: "New entry") {
            Image(systemName: "waveform")
                .font(.system(size: 19, weight: .semibold))
        } action: {
            taps += 1
            action()
        }
        .accessibilityLabel("Record a new entry")
        .sensoryFeedback(.impact, trigger: taps)
        .padding(.top, 12)
    }
}

struct ListHeader: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 14) {
            Text(title)
                .font(.journalLabel)
                .foregroundStyle(Color.journalMuted)
                .textCase(nil)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle()
                .fill(Color.primary.opacity(0.13))
                .frame(height: 1)
                .accessibilityHidden(true)
        }
        .padding(.top, 8)
        .padding(.bottom, 6)
        .listRowInsets(EdgeInsets(top: 0, leading: 22, bottom: 0, trailing: 22))
        .listRowBackground(Color.paper)
    }
}

struct EntryRow: View {
    let entry: Entry
    @Environment(\.dynamicTypeSize) private var typeSize

    private var dateLabel: String {
        let date = entry.createdAt
        let calendar = Calendar.current
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) {
            return "\(JournalDates.bucket(for: date)), \(date.formatted(date: .omitted, time: .shortened))"
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(entry.displayTitle)
                    .font(.journalAction)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if entry.isProcessing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.journalMuted)
                        .accessibilityLabel(entry.status == .transcribing ? "Transcribing" : "Summarizing")
                }
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text(dateLabel)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(formatTime(entry.duration)).monospacedDigit()
            }
            .font(.journalMeta)
            .foregroundStyle(Color.journalMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .multilineTextAlignment(.leading)
    }
}
