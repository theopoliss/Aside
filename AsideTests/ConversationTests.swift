import Foundation
import SwiftData
import Testing
@testable import Aside

extension PipelineTests {
    /// An entry that has been through the pipeline, so there is something to ask about.
    private func makeProcessedEntry() async throws -> Entry {
        let entry = try makeEntry()
        await Pipeline.process(entry, client: StubOpenAI.client(), in: context)
        try? FileManager.default.removeItem(at: entry.audioURL)
        return entry
    }

    private func savedConversations() throws -> [Conversation] {
        try context.fetch(FetchDescriptor<Conversation>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    @Test func `each exchange is saved under a conversation named after its first message`() async throws {
        let entry = try await makeProcessedEntry()
        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client())
        await session.ask("And when?", in: context, client: StubOpenAI.client())

        let conversation = try #require(try savedConversations().first)
        #expect(try savedConversations().count == 1)
        #expect(conversation.title == "What did I decide?")
        #expect(session.conversation?.id == conversation.id)

        let turns = conversation.turns.sorted { $0.createdAt < $1.createdAt }
        #expect(turns.map(\.question) == ["What did I decide?", "And when?"])
        #expect(turns.map(\.answer) == Array(repeating: "You said you were looking for permission to take it.", count: 2))
        #expect(turns.first?.entryIDs == [entry.id])
        #expect(turns.map(\.id) == session.turns.map(\.id))
    }

    @Test func `a saved conversation reopens with its replies and entries, and can be continued`() async throws {
        let entry = try await makeProcessedEntry()
        let first = AskSession()
        await first.ask("What did I decide?", in: context, client: StubOpenAI.client())
        let conversation = try #require(first.conversation)

        let later = AskSession()
        later.open(conversation, in: context)
        #expect(later.turns.map(\.question) == ["What did I decide?"])
        #expect(later.turns.first?.answer == "You said you were looking for permission to take it.")
        #expect(later.turns.first?.entries.map(\.id) == [entry.id])
        #expect(later.turns.first?.isLoading == false)

        await later.ask("And when?", in: context, client: StubOpenAI.client())
        #expect(try savedConversations().count == 1)
        #expect(conversation.turns.count == 2)
    }

    @Test func `the conversation on screen comes back after a relaunch`() async throws {
        _ = try await makeProcessedEntry()
        let before = AskSession()
        await before.ask("What did I decide?", in: context, client: StubOpenAI.client())
        defer { UserDefaults.standard.removeObject(forKey: AskSession.currentKey) }

        let after = AskSession()
        after.restore(in: context)
        #expect(after.conversation?.id == before.conversation?.id)
        #expect(after.turns.map(\.question) == ["What did I decide?"])

        // Starting a new conversation is remembered too.
        after.reset()
        let fresh = AskSession()
        fresh.restore(in: context)
        #expect(fresh.conversation == nil)
        #expect(fresh.turns.isEmpty)
    }

    @Test func `a new conversation is saved separately`() async throws {
        _ = try await makeProcessedEntry()
        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client())
        session.reset()
        #expect(session.turns.isEmpty)
        await session.ask("And the move?", in: context, client: StubOpenAI.client())

        #expect(try savedConversations().map(\.title) == ["What did I decide?", "And the move?"])
    }

    @Test func `a message that fails is not saved, and asking again saves it once`() async throws {
        _ = try await makeProcessedEntry()
        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client(failing: true))
        #expect(session.turns.first?.error != nil)
        #expect(try savedConversations().isEmpty)
        #expect(try context.fetch(FetchDescriptor<ConversationTurn>()).isEmpty)

        await session.askAgain(in: context, client: StubOpenAI.client())
        #expect(session.turns.count == 1)
        #expect(session.turns.first?.error == nil)
        #expect(try savedConversations().count == 1)
        #expect(try context.fetch(FetchDescriptor<ConversationTurn>()).count == 1)
    }

    @Test func `a failed follow-up leaves the earlier exchange saved`() async throws {
        _ = try await makeProcessedEntry()
        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client())
        await session.ask("And when?", in: context, client: StubOpenAI.client(failing: true))

        let conversation = try #require(try savedConversations().first)
        #expect(conversation.turns.map(\.question) == ["What did I decide?"])
        #expect(session.conversation?.id == conversation.id)
        #expect(session.turns.count == 2)
    }

    @Test func `deleting the conversation on screen clears it and its turns`() async throws {
        _ = try await makeProcessedEntry()
        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client())
        let conversation = try #require(session.conversation)

        session.delete(conversation, in: context)
        #expect(session.turns.isEmpty)
        #expect(session.conversation == nil)
        #expect(try savedConversations().isEmpty)
        #expect(try context.fetch(FetchDescriptor<ConversationTurn>()).isEmpty)
    }

    @Test func `a reply still links to the entries that remain after one is deleted`() async throws {
        let entry = try await makeProcessedEntry()
        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client())
        let conversation = try #require(session.conversation)

        context.delete(entry)
        try context.save()

        let later = AskSession()
        later.open(conversation, in: context)
        #expect(later.turns.first?.answer.isEmpty == false)
        #expect(later.turns.first?.entries.isEmpty == true)
    }

    @Test func `conversations are found by what was asked or answered`() {
        let conversation = Conversation(title: "How did the interviews go?")
        conversation.turns.append(ConversationTurn(question: "How did the interviews go?", answer: "It felt like a conversation, not a test."))
        context.insert(conversation)
        #expect(conversation.matches("interviews"))
        #expect(conversation.matches("not a TEST"))
        #expect(!conversation.matches("garden"))
    }
}

struct StoreUpgradeTests {
    /// The journals already on a phone were created before conversations existed.
    @Test func `a journal saved before conversations existed opens with its entries intact`() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "upgrade-\(UUID().uuidString).store")
        defer {
            for suffix in ["", "-shm", "-wal"] {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
            }
        }

        do {
            let old = Schema([Entry.self, Theme.self, Highlight.self, Passage.self])
            let container = try ModelContainer(for: old, configurations: ModelConfiguration(schema: old, url: url))
            let entry = Entry(fileName: "kept.m4a", duration: 12, waveform: [0.5])
            entry.title = "Before the upgrade"
            entry.highlights.append(Highlight(quote: "Still here.", start: 3))
            let theme = Theme(name: "Job Search", detail: "Offers and interviews.")
            container.mainContext.insert(entry)
            container.mainContext.insert(theme)
            entry.themes = [theme]
            try container.mainContext.save()
        }

        let schema = Schema(JournalSchema.models)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = container.mainContext
        let entry = try #require(try context.fetch(FetchDescriptor<Entry>()).first)
        #expect(entry.title == "Before the upgrade")
        #expect(entry.highlights.map(\.quote) == ["Still here."])
        #expect(entry.themes.map(\.name) == ["Job Search"])

        let conversation = Conversation(title: "What did I decide?")
        conversation.turns.append(ConversationTurn(question: "What did I decide?", answer: "To call Dana.", entryIDs: [entry.id]))
        context.insert(conversation)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<ConversationTurn>()).first?.entryIDs == [entry.id])
    }
}
