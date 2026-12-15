import SwiftData
import SwiftUI

/// A conversation with the journal, laid out the way chat apps lay one out: your messages in
/// bubbles on the right, replies as plain text across the page, the composer at the bottom.
struct AskView: View {
    @Environment(\.modelContext) private var context
    @Query private var conversations: [Conversation]
    @State private var session = AskSession()
    @State private var draft = ""
    @State private var showingConversations = false
    @State private var sends = 0
    @State private var path = NavigationPath()
    /// The height of the page below the navigation bar.
    @State private var pageHeight: CGFloat = 0
    @FocusState private var isFocused: Bool

    private let suggestions: [(lead: String, rest: String)] = [
        ("What's been on my mind", "this month?"),
        ("What did I say", "I wanted to change?"),
        ("What have I", "been putting off?"),
    ]
    private let padding: CGFloat = 16

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(session.turns) { turn in
                            let isLast = turn.id == session.turns.last?.id
                            TurnView(turn: turn) { session.retry(in: context) }
                                .padding(.top, padding)
                                // The newest message goes to the top of the screen with a page of
                                // room beneath it, so the reply arrives without anything scrolling.
                                .frame(minHeight: isLast ? pageHeight : nil, alignment: .top)
                                .id(turn.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, padding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .task(id: NewestTurn(id: session.turns.last?.id, hasRoom: pageHeight > 0)) {
                    // Wait for the page to be measured: until then the newest message has no
                    // room beneath it and cannot reach the top. A conversation brought back at
                    // launch can be in place before that.
                    //
                    // A task and not `onChange`, which runs in the same update that creates the
                    // message: a scroll asked for there is sometimes dropped, there being
                    // nothing laid out to scroll to yet. A task starts once the update is done.
                    guard let newest = session.turns.last?.id, pageHeight > 0 else { return }
                    withAnimation(.spring(response: 0.4, dampingFraction: 1)) {
                        proxy.scrollTo(newest, anchor: .top)
                    }
                }
            }
            .overlay {
                if session.turns.isEmpty { greeting }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    if session.turns.isEmpty { suggestionCards }
                    composer
                }
                .padding(.vertical, 8)
                .background { ScrollEdgeFade() }
            }
            .animation(.spring(response: 0.35, dampingFraction: 1), value: session.turns.isEmpty)
            .sensoryFeedback(.impact(weight: .light), trigger: sends)
            .navigationTitle("Ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !conversations.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Conversations", systemImage: "clock.arrow.circlepath") {
                            showingConversations = true
                        }
                    }
                }
                if !session.turns.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("New Conversation", systemImage: "square.and.pencil") {
                            session.reset()
                        }
                    }
                }
            }
            .sheet(isPresented: $showingConversations) {
                ConversationsView { conversation in
                    session.open(conversation, in: context)
                } delete: { conversation in
                    session.delete(conversation, in: context)
                }
            }
            .task {
                session.restore(in: context)
            }
            .journalDestinations()
            .bottomChrome(tab: .ask, depth: path.count)
            // Measured out here, around the composer and the room kept for the tab bar, so
            // that neither of them counts: everything below the navigation bar, including what
            // those and the keyboard cover. Deliberately not the visible height of the
            // conversation, which changes while a message is being sent (the keyboard leaves,
            // the tab bar returns, the suggestions go) and would be out of date when the scroll
            // happens, stopping the message short of the top.
            .onGeometryChange(for: CGFloat.self) { proxy in
                (proxy.size.height + proxy.safeAreaInsets.bottom).rounded()
            } action: { height in
                pageHeight = height
            }
        }
    }

    private var greeting: some View {
        VStack(spacing: 8) {
            Text("What do you want to look back on?")
                .font(.title2.weight(.semibold))
            Text("Answers come from your own entries.")
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .transition(.opacity)
    }

    private var suggestionCards: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(suggestions, id: \.lead) { suggestion in
                    Button {
                        send("\(suggestion.lead) \(suggestion.rest)")
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.lead)
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.primary)
                            Text(suggestion.rest)
                                .foregroundStyle(Color.secondary)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel("\(suggestion.lead) \(suggestion.rest)")
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollIndicators(.hidden)
        .transition(.opacity)
    }

    /// The text field and one button, which sends, or stops the reply while one is being written.
    private var composer: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField("Ask about your journal", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($isFocused)
                .padding(.leading, 18)
                .padding(.vertical, 13)
            Button {
                if session.isBusy {
                    session.stop()
                } else {
                    send(draft)
                }
            } label: {
                Image(systemName: session.isBusy ? "stop.fill" : "arrow.up")
                    .font(.subheadline.weight(.bold))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 34, height: 34)
                    // The fixed label colour: `Color.primary` turns translucent over the bar's material.
                    .background(Color(.label), in: Circle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(session.isBusy ? "Stop" : "Send")
            .opacity(session.isBusy || hasDraft ? 1 : 0.25)
            .disabled(!session.isBusy && !hasDraft)
            .padding(6)
        }
        .chromeSurface(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !session.isBusy else { return }
        draft = ""
        isFocused = false
        sends += 1
        session.send(question, in: context)
    }
}

/// One exchange: the message in a bubble on the right, the reply beneath it across the page.
/// What the conversation scrolls to, and whether the page has been measured so that it can.
private struct NewestTurn: Equatable {
    var id: AskTurn.ID?
    var hasRoom: Bool
}

private struct TurnView: View {
    let turn: AskTurn
    var retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(turn.question)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.leading, 48)
                .frame(maxWidth: .infinity, alignment: .trailing)

            if !turn.answer.isEmpty {
                ReplyText(text: turn.answer)
            }

            if let error = turn.error {
                VStack(alignment: .leading, spacing: 12) {
                    Text(error)
                        .foregroundStyle(.red)
                    Button("Try Again", action: retry)
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                }
            } else if turn.isLoading {
                if turn.answer.isEmpty { ThinkingDot() }
            } else if turn.answer.isEmpty {
                Text("Stopped")
                    .foregroundStyle(.secondary)
            } else {
                ReplyFooter(turn: turn)
            }
        }
    }
}

/// The reply's paragraphs and list items, with bold and italics rendered.
private struct ReplyText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(AskReply.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text):
                    Text(styled(text))
                case .item(let marker, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(marker)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text(styled(text))
                    }
                }
            }
        }
        .lineSpacing(5)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func styled(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// Under a finished reply: the entries it rests on, each opening that entry, and a copy button.
private struct ReplyFooter: View {
    let turn: AskTurn
    @State private var copies = 0
    @State private var justCopied = false

    private var entries: [Entry] {
        turn.entries.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !entries.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(entries) { entry in
                            NavigationLink(value: EntryLink(entry: entry)) {
                                HStack(spacing: 6) {
                                    Image(systemName: "waveform")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.secondary)
                                        .accessibilityHidden(true)
                                    Text(entry.displayTitle)
                                        .lineLimit(1)
                                }
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(maxWidth: 240)
                                .background(Color(.secondarySystemFill), in: Capsule())
                            }
                            .buttonStyle(PressScale())
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }

            Button {
                UIPasteboard.general.string = turn.answer
                copies += 1
                justCopied = true
            } label: {
                Image(systemName: justCopied ? "checkmark" : "square.on.square")
                    .font(.footnote.weight(.medium))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 44, height: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(justCopied ? "Copied" : "Copy reply")
            .sensoryFeedback(.success, trigger: copies)
            .task(id: copies) {
                guard copies > 0 else { return }
                try? await Task.sleep(for: .seconds(1.5))
                justCopied = false
            }
        }
    }
}

/// Shown while waiting for the first words of a reply.
private struct ThinkingDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    var body: some View {
        Circle()
            .fill(Color.primary)
            .frame(width: 12, height: 12)
            .scaleEffect(isDimmed && !reduceMotion ? 0.7 : 1)
            .opacity(isDimmed ? 0.35 : 1)
            .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: isDimmed)
            .onAppear { isDimmed = true }
            .frame(height: 22)
            .accessibilityLabel("Thinking")
    }
}
