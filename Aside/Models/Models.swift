import Foundation
import SwiftData

/// A timed piece of transcript. Times are seconds from the start of the recording.
nonisolated struct Segment: Codable, Hashable, Sendable {
    var start: Double
    var end: Double
    var text: String
}

enum EntryStatus: String {
    case local, transcribing, analyzing, ready, failed
}

@Model
final class Entry {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    /// Empty until the model names the entry or the user renames it.
    var title: String
    var audioFileName: String
    var duration: Double
    /// `[Float]` peaks in 0...1, packed.
    var waveformData: Data
    var transcript: String
    /// JSON `[Segment]`.
    var segmentsData: Data
    var summary: String
    var statusRaw: String
    var errorMessage: String?

    @Relationship(deleteRule: .cascade, inverse: \Highlight.entry) var highlights: [Highlight] = []
    @Relationship(deleteRule: .cascade, inverse: \Passage.entry) var passages: [Passage] = []
    var themes: [Theme] = []

    init(fileName: String, duration: Double, waveform: [Float], createdAt: Date = .now) {
        id = UUID()
        self.createdAt = createdAt
        title = ""
        audioFileName = fileName
        self.duration = duration
        waveformData = waveform.packed
        transcript = ""
        segmentsData = Data()
        summary = ""
        statusRaw = EntryStatus.transcribing.rawValue
    }

    var status: EntryStatus {
        get { EntryStatus(rawValue: statusRaw) ?? .failed }
        set { statusRaw = newValue.rawValue }
    }

    var isProcessing: Bool { status == .transcribing || status == .analyzing }

    var waveform: [Float] { [Float](packed: waveformData) }

    var segments: [Segment] {
        get { (try? JSONDecoder().decode([Segment].self, from: segmentsData)) ?? [] }
        set { segmentsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var audioURL: URL { Recordings.url(for: audioFileName) }

    var displayTitle: String {
        title.isEmpty ? "Untitled entry" : title
    }

    func matches(_ query: String) -> Bool {
        title.localizedCaseInsensitiveContains(query)
            || summary.localizedCaseInsensitiveContains(query)
            || transcript.localizedCaseInsensitiveContains(query)
    }
}

/// An ongoing thread in the author's life that entries are filed under.
@Model
final class Theme {
    @Attribute(.unique) var id: UUID
    var name: String
    /// One sentence saying what belongs here. Shown to the model when it files new entries.
    var detail: String
    /// The "where this stands" note, rewritten as entries arrive.
    var summary: String
    var createdAt: Date
    var updatedAt: Date

    @Relationship(inverse: \Entry.themes) var entries: [Entry] = []

    init(name: String, detail: String, createdAt: Date = .now) {
        id = UUID()
        self.name = name
        self.detail = detail
        summary = ""
        self.createdAt = createdAt
        updatedAt = createdAt
    }
}

/// A quote worth hearing again, with where it sits in the recording when that is known.
@Model
final class Highlight {
    var quote: String
    var start: Double?
    var entry: Entry?

    init(quote: String, start: Double?) {
        self.quote = quote
        self.start = start
    }
}

/// A stretch of transcript with its embedding, used to answer questions about the journal.
@Model
final class Passage {
    var text: String
    var start: Double?
    /// `[Float]` embedding, packed.
    var embedding: Data
    var entry: Entry?

    init(text: String, start: Double?, embedding: [Float]) {
        self.text = text
        self.start = start
        self.embedding = embedding.packed
    }
}

/// A conversation in Ask, kept so it can be reopened and continued.
@Model
final class Conversation {
    @Attribute(.unique) var id: UUID
    /// The first message, which is how the conversation is listed.
    var title: String
    var createdAt: Date
    /// When the last reply arrived.
    var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \ConversationTurn.conversation) var turns: [ConversationTurn] = []

    init(title: String, createdAt: Date = .now) {
        id = UUID()
        self.title = title
        self.createdAt = createdAt
        updatedAt = createdAt
    }

    func matches(_ query: String) -> Bool {
        title.localizedCaseInsensitiveContains(query) || turns.contains {
            $0.question.localizedCaseInsensitiveContains(query) || $0.answer.localizedCaseInsensitiveContains(query)
        }
    }
}

/// One message in a conversation and the reply to it.
@Model
final class ConversationTurn {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var question: String
    /// Empty if the app closed before a reply arrived.
    var answer: String
    /// JSON `[UUID]`: the entries the reply rests on, most important first. Kept as ids, not as a
    /// relationship, so deleting an entry needs no bookkeeping here; its id just stops resolving.
    var entryIDsData: Data
    var conversation: Conversation?

    init(id: UUID = UUID(), question: String, answer: String = "", entryIDs: [UUID] = [], createdAt: Date = .now) {
        self.id = id
        self.createdAt = createdAt
        self.question = question
        self.answer = answer
        entryIDsData = (try? JSONEncoder().encode(entryIDs)) ?? Data()
    }

    var entryIDs: [UUID] {
        get { (try? JSONDecoder().decode([UUID].self, from: entryIDsData)) ?? [] }
        set { entryIDsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

/// Every model the journal stores. Adding a model here is a change SwiftData migrates by itself.
nonisolated enum JournalSchema {
    static let models: [any PersistentModel.Type] = [
        Entry.self, Theme.self, Highlight.self, Passage.self, Conversation.self, ConversationTurn.self,
    ]
}

nonisolated enum Recordings {
    static var directory: URL {
        URL.documentsDirectory.appending(path: "Recordings", directoryHint: .isDirectory)
    }

    static func url(for fileName: String) -> URL {
        directory.appending(path: fileName)
    }
}

nonisolated extension Array where Element == Float {
    var packed: Data {
        withUnsafeBufferPointer { Data(buffer: $0) }
    }

    init(packed data: Data) {
        self = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
