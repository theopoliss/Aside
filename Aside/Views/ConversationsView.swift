import SwiftData
import SwiftUI

/// The saved conversations, most recent first, grouped by when they were last active. Choosing
/// one opens it in Ask.
struct ConversationsView: View {
    var open: (Conversation) -> Void
    var delete: (Conversation) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @State private var search = ""

    private var filtered: [Conversation] {
        search.isEmpty ? conversations : conversations.filter { $0.matches(search) }
    }

    private var sections: [(title: String, conversations: [Conversation])] {
        var result: [(title: String, conversations: [Conversation])] = []
        for conversation in filtered {
            let title = JournalDates.bucket(for: conversation.updatedAt)
            if result.last?.title == title {
                result[result.count - 1].conversations.append(conversation)
            } else {
                result.append((title, [conversation]))
            }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(sections, id: \.title) { section in
                    Section {
                        ForEach(section.conversations) { conversation in
                            Button {
                                open(conversation)
                                dismiss()
                            } label: {
                                ConversationRow(conversation: conversation)
                            }
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    delete(conversation)
                                }
                            }
                        }
                    } header: {
                        ListHeader(section.title)
                    }
                    .listRowBackground(Color.paper)
                    .listRowInsets(EdgeInsets(top: 8, leading: 22, bottom: 8, trailing: 22))
                }
            }
            .journalList()
            .overlay {
                if conversations.isEmpty {
                    ContentUnavailableView(
                        "No conversations", systemImage: "bubble.left.and.bubble.right",
                        description: Text("What you ask about your journal is kept here.")
                    )
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .navigationTitle("Conversations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("Conversations").font(.journalTitle(22)) }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search")
        }
    }
}

private struct ConversationRow: View {
    let conversation: Conversation

    /// The latest reply, as a line of plain text.
    private var preview: String {
        let latest = conversation.turns.max { $0.createdAt < $1.createdAt }
        return AskReply.plainText(latest?.answer ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(conversation.title)
                .font(.journalTitle(21))
                .foregroundStyle(Color.primary)
                .lineLimit(2)
            if !preview.isEmpty {
                Text(preview)
                    .font(.journalSummary)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(2)
            }
            Text(JournalDates.label(for: conversation.updatedAt))
                .font(.journalMeta)
                .foregroundStyle(Color.secondary)
                .padding(.top, 2)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
