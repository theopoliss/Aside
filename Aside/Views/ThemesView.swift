import SwiftData
import SwiftUI

struct ThemesView: View {
    @Query(sort: \Theme.updatedAt, order: .reverse) private var themes: [Theme]
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            List(themes) { theme in
                NavigationLink(value: theme) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(theme.name)
                            .font(.headline)
                        let preview = theme.summary.isEmpty ? theme.detail : theme.summary
                        if !preview.isEmpty {
                            Text(preview)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        HStack {
                            Text("^[\(theme.entries.count) entry](inflect: true)")
                            Spacer()
                            Text(JournalDates.bucket(for: theme.updatedAt) == "Yesterday" ? "Yesterday" : JournalDates.label(for: theme.updatedAt))
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if themes.isEmpty {
                    ContentUnavailableView(
                        "No themes yet", systemImage: "square.stack.3d.up",
                        description: Text("As you record, entries are filed under the threads that keep coming up in your life.")
                    )
                }
            }
            .navigationTitle("Themes")
            .journalDestinations()
            .bottomChrome(tab: .themes, depth: path.count)
            .task {
                if Launch.has("-openTheme"), path.isEmpty, let first = themes.first {
                    path.append(first)
                }
            }
        }
    }
}

struct ThemeDetailView: View {
    let theme: Theme

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Theme.name) private var allThemes: [Theme]
    @State private var isRenaming = false
    @State private var draftName = ""
    @State private var confirmingDelete = false

    private var entries: [Entry] {
        theme.entries.sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        if theme.modelContext == nil || theme.isDeleted {
            Color.clear
        } else {
            content
        }
    }

    private var content: some View {
        List {
            Section {
                if theme.summary.isEmpty {
                    Text(theme.detail.isEmpty ? "A note will appear here once entries have been processed." : theme.detail)
                        .foregroundStyle(.secondary)
                } else {
                    Text(theme.summary)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                }
            } header: {
                ListHeader("Where this stands")
            }
            Section {
                ForEach(entries) { entry in
                    NavigationLink(value: EntryLink(entry: entry)) {
                        EntryRow(entry: entry)
                    }
                    .swipeActions {
                        Button("Remove", systemImage: "minus.circle") {
                            theme.entries.removeAll { $0.id == entry.id }
                            refreshNote(of: theme)
                        }
                    }
                }
            } header: {
                ListHeader(entries.count == 1 ? "1 entry" : "\(entries.count) entries")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(theme.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { menu }
        }
        .alert("Rename Theme", isPresented: $isRenaming) {
            TextField("Name", text: $draftName)
            Button("Save") {
                let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { theme.name = name }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var menu: some View {
        Menu {
            Button("Rename", systemImage: "pencil") {
                draftName = theme.name
                isRenaming = true
            }
            let others = allThemes.filter { $0.id != theme.id }
            if !others.isEmpty {
                Menu("Merge Into…", systemImage: "arrow.triangle.merge") {
                    ForEach(others) { other in
                        Button(other.name) { merge(into: other) }
                    }
                }
            }
            Divider()
            Button("Delete Theme", systemImage: "trash", role: .destructive) {
                confirmingDelete = true
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        // Attached to the menu button so the confirmation appears beside it, where the tap was.
        .confirmationDialog("Delete “\(theme.name)”? Its entries stay in your journal.", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Theme", role: .destructive) {
                dismiss()
                context.delete(theme)
            }
        }
    }

    private func merge(into target: Theme) {
        for entry in theme.entries where !target.entries.contains(where: { $0.id == entry.id }) {
            target.entries.append(entry)
        }
        target.updatedAt = max(target.updatedAt, theme.updatedAt)
        dismiss()
        context.delete(theme)
        refreshNote(of: target)
    }

    private func refreshNote(of theme: Theme) {
        Task { await Pipeline.refreshSummary(of: theme, in: context) }
    }
}
