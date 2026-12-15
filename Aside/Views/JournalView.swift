import SwiftData
import SwiftUI

struct JournalView: View {
    @Environment(\.modelContext) private var context
    @Environment(Player.self) private var player
    @Query(sort: \Entry.createdAt, order: .reverse) private var entries: [Entry]
    @State private var path = NavigationPath()
    @State private var search = ""
    @State private var showingSettings = false
    @State private var hasAPIKey = AppConfig.hasAPIKey || Launch.isDemo
    @State private var pendingDelete: Entry?

    private var filtered: [Entry] {
        search.isEmpty ? entries : entries.filter { $0.matches(search) }
    }

    /// Entries grouped the way Notes groups them: today, yesterday, the last week, then by month.
    private var sections: [(title: String, entries: [Entry])] {
        var result: [(title: String, entries: [Entry])] = []
        for entry in filtered {
            let title = JournalDates.bucket(for: entry.createdAt)
            if result.last?.title == title {
                result[result.count - 1].entries.append(entry)
            } else {
                result.append((title, [entry]))
            }
        }
        return result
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
                        }
                    }
                }
                ForEach(sections, id: \.title) { section in
                    Section {
                        ForEach(section.entries) { entry in
                            NavigationLink(value: EntryLink(entry: entry)) {
                                EntryRow(entry: entry)
                            }
                            .swipeActions {
                                Button("Delete", systemImage: "trash") { pendingDelete = entry }
                                    .tint(.red)
                            }
                        }
                    } header: {
                        ListHeader(section.title)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView("No entries yet", systemImage: "waveform", description: Text("Tap the red button and start talking."))
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .navigationTitle("Aside")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                }
            }
            .journalDestinations()
            .bottomChrome(tab: .journal, depth: path.count)
            // Pinned to the navigation bar: the default placement on newer systems is the bottom
            // edge, where the tab bar already is.
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search")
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
                    pendingDelete?.delete(from: context, player: player)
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

/// A section title set the way Notes sets them: bold, in the text colour, not small capitals.
struct ListHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.title3.bold())
            .foregroundStyle(Color.primary)
            .textCase(nil)
            .listRowInsets(EdgeInsets(top: 12, leading: 4, bottom: 8, trailing: 4))
    }
}

struct EntryRow: View {
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.displayTitle)
                .font(.headline)
                .lineLimit(2)

            switch entry.status {
            case .transcribing, .analyzing:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(entry.status == .transcribing ? "Transcribing…" : "Summarising…")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            case .failed:
                Text(entry.errorMessage ?? "Processing failed.")
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            case .ready:
                if !entry.summary.isEmpty {
                    Text(entry.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            HStack(spacing: 8) {
                Text(JournalDates.label(for: entry.createdAt))
                    .foregroundStyle(.secondary)
                if !entry.themes.isEmpty {
                    Text(entry.themes.map(\.name).sorted().joined(separator: ", "))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(formatTime(entry.duration))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }
}
