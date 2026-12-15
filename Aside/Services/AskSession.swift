import Foundation
import Observation
import SwiftData

/// An entry offered to the model for one question, with the parts of its recording closest to it.
struct AskSource {
    let number: Int
    let entry: Entry
    var excerpts: [String] = []
}

struct AskTurn: Identifiable {
    var id = UUID()
    let question: String
    /// The reply as shown, without the model's closing line of entry numbers.
    var answer = ""
    /// The entries the reply rests on, most important first.
    var entries: [Entry] = []
    var isLoading = true
    var error: String?
}

/// The conversation on screen in Ask. For each message it finds the entries most likely to bear
/// on it and streams a reply. Exchanges are saved as they complete, so a conversation can be
/// reopened later; a message that got no reply is not kept.
@Observable
final class AskSession {
    private(set) var turns: [AskTurn] = []
    private(set) var isBusy = false
    /// The saved conversation on screen. Nil for a new one until its first message is sent.
    private(set) var conversation: Conversation?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// The most entries shown under one reply.
    static let entryLimit = 4
    /// Where the id of the conversation on screen is kept between launches.
    static let currentKey = "ask.conversation"

    func send(_ question: String, in context: ModelContext) {
        run { await self.ask(question, in: context) }
    }

    /// Asks the last question again after it failed.
    func retry(in context: ModelContext) {
        run { await self.askAgain(in: context) }
    }

    /// Stops the reply being written. What has arrived so far stays.
    func stop() {
        task?.cancel()
    }

    /// Starts a new conversation. The one on screen stays in the saved list.
    func reset() {
        stop()
        turns = []
        show(nil)
    }

    func open(_ conversation: Conversation, in context: ModelContext) {
        stop()
        let saved = conversation.turns.sorted { $0.createdAt < $1.createdAt }
        let ids = Array(Set(saved.flatMap(\.entryIDs)))
        let found = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        let entries = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        turns = saved.map { turn in
            AskTurn(id: turn.id, question: turn.question, answer: turn.answer, entries: turn.entryIDs.compactMap { entries[$0] }, isLoading: false)
        }
        show(conversation)
    }

    func delete(_ conversation: Conversation, in context: ModelContext) {
        if conversation.id == self.conversation?.id { reset() }
        context.delete(conversation)
        try? context.save()
    }

    /// Brings back the conversation that was on screen when the app was last open.
    func restore(in context: ModelContext) {
        guard conversation == nil, turns.isEmpty else { return }
        var descriptor = FetchDescriptor<Conversation>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        // `-openConversation` opens the most recent one, for development.
        if !Launch.has("-openConversation") {
            guard !Launch.isDemo,
                  let id = UserDefaults.standard.string(forKey: Self.currentKey).flatMap(UUID.init(uuidString:)) else { return }
            descriptor.predicate = #Predicate { $0.id == id }
        }
        if let conversation = try? context.fetch(descriptor).first {
            open(conversation, in: context)
        }
    }

    func ask(_ question: String, in context: ModelContext, client: OpenAIClient? = nil) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        let history = turns.filter { $0.error == nil && !$0.answer.isEmpty }.suffix(4)
        let turn = AskTurn(question: question)
        turns.append(turn)
        let saved = save(turn, in: context)

        var raw = ""
        var entries: [Entry] = []
        var failure: String?
        do {
            let (sources, stream) = try await reply(to: question, after: Array(history), client: client, in: context)
            for try await delta in stream {
                raw += delta
                edit(turn.id) { $0.answer = AskReply.parse(raw).text }
            }
            entries = AskReply.parse(raw).cited.prefix(Self.entryLimit).compactMap { number in
                sources.first { $0.number == number }?.entry
            }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
        let answer = AskReply.parse(raw).text
        edit(turn.id) { turn in
            turn.entries = entries
            turn.error = failure
            turn.isLoading = false
        }

        // Finished against the saved turn itself, not whatever is on screen: the conversation may
        // have been changed or deleted while the reply was arriving.
        guard saved.modelContext != nil, !saved.isDeleted else { return }
        if answer.isEmpty {
            discard(saved, in: context)
        } else {
            saved.answer = answer
            saved.entryIDs = entries.map(\.id)
            saved.conversation?.updatedAt = .now
        }
        try? context.save()
    }

    func askAgain(in context: ModelContext, client: OpenAIClient? = nil) async {
        guard !isBusy, let last = turns.last, last.error != nil else { return }
        turns.removeLast()
        await ask(last.question, in: context, client: client)
    }

    private func run(_ work: @escaping () async -> Void) {
        guard task == nil else { return }
        task = Task {
            await work()
            task = nil
        }
    }

    /// Changes a turn if it is still on screen; the conversation may have been changed mid-reply.
    private func edit(_ id: UUID, _ change: (inout AskTurn) -> Void) {
        guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
        change(&turns[index])
    }

    private func show(_ conversation: Conversation?) {
        self.conversation = conversation
        // The sample journal lives in memory, so there is nothing of it to come back to.
        guard !Launch.isDemo else { return }
        UserDefaults.standard.set(conversation?.id.uuidString, forKey: Self.currentKey)
    }

    /// Saves the message straight away, starting a conversation if this is its first, so that it
    /// survives the app closing before the reply arrives.
    private func save(_ turn: AskTurn, in context: ModelContext) -> ConversationTurn {
        let conversation: Conversation
        if let current = self.conversation, current.modelContext != nil, !current.isDeleted {
            conversation = current
        } else {
            let title = turn.question.split(whereSeparator: \.isNewline).joined(separator: " ")
            conversation = Conversation(title: title)
            context.insert(conversation)
            show(conversation)
        }
        let saved = ConversationTurn(id: turn.id, question: turn.question)
        conversation.turns.append(saved)
        try? context.save()
        return saved
    }

    /// Removes a message that got no reply, and its conversation if that was all it held.
    private func discard(_ saved: ConversationTurn, in context: ModelContext) {
        let conversation = saved.conversation
        conversation?.turns.removeAll { $0.id == saved.id }
        context.delete(saved)
        if let conversation, conversation.turns.isEmpty {
            if conversation.id == self.conversation?.id { show(nil) }
            context.delete(conversation)
        }
    }

    private func reply(
        to question: String, after history: [AskTurn], client: OpenAIClient?, in context: ModelContext
    ) async throws -> (sources: [AskSource], stream: AsyncThrowingStream<String, Error>) {
        #if DEBUG
        if client == nil, Launch.isDemo { return DemoData.reply(in: context) }
        #endif
        let client = try client ?? OpenAIClient.current()

        // A follow-up ("and before that?") only means something next to the question it follows.
        let query = [history.last?.question, question].compactMap { $0 }.joined(separator: "\n")
        let sources = try await retrieve(for: query, client: client, in: context)

        var messages = [ChatMessage(role: "system", content: Prompts.ask)]
        for turn in history {
            messages.append(ChatMessage(role: "user", content: turn.question))
            messages.append(ChatMessage(role: "assistant", content: turn.answer))
        }
        let listing = sources.map { source in
            var lines = ["[\(source.number)] \(source.entry.createdAt.formatted(date: .abbreviated, time: .omitted)), \"\(source.entry.displayTitle)\""]
            if !source.entry.summary.isEmpty {
                lines.append("Summary: \(source.entry.summary)")
            }
            if !source.excerpts.isEmpty {
                lines.append("From the recording:")
                lines += source.excerpts.map { "\"\($0)\"" }
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
        messages.append(ChatMessage(role: "user", content: """
        Today is \(Date.now.formatted(date: .complete, time: .omitted)).

        Entries:

        \(listing)

        Message: \(question)
        """))

        return (sources, client.streamText(model: AppConfig.deepModel, messages: messages))
    }

    /// The entries whose recordings come closest to the question, each with its matching passages,
    /// then the rest of the last month's entries by summary alone, so that broad questions
    /// ("what's been on my mind lately?") have something to draw on.
    private func retrieve(for query: String, client: OpenAIClient, in context: ModelContext) async throws -> [AskSource] {
        let passages = try context.fetch(FetchDescriptor<Passage>()).filter { $0.entry != nil }
        guard !passages.isEmpty else {
            throw AppError(message: "There is nothing to search yet. Record an entry, and ask again once it has been processed.")
        }
        guard let vector = try await client.embed([query], model: AppConfig.embeddingModel).first else {
            throw AppError(message: "The question could not be processed.")
        }

        let nearest = passages
            .map { (passage: $0, score: TextTools.similarity(vector, $0.embedding)) }
            .sorted { $0.score > $1.score }
            .prefix(10)
            .map(\.passage)

        var sources: [AskSource] = []
        for passage in nearest {
            guard let entry = passage.entry else { continue }
            if let index = sources.firstIndex(where: { $0.entry.id == entry.id }) {
                sources[index].excerpts.append(passage.text)
            } else {
                sources.append(AskSource(number: sources.count + 1, entry: entry, excerpts: [passage.text]))
            }
        }

        let monthAgo = Date.now.addingTimeInterval(-30 * 24 * 3600)
        var recent = FetchDescriptor<Entry>(
            predicate: #Predicate { $0.createdAt > monthAgo && $0.summary != "" },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        recent.fetchLimit = 12
        for entry in (try? context.fetch(recent)) ?? [] where !sources.contains(where: { $0.entry.id == entry.id }) {
            sources.append(AskSource(number: sources.count + 1, entry: entry))
        }
        return sources
    }
}
