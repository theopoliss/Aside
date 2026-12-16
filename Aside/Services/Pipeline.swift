import Foundation
import OSLog
import SwiftData
import UIKit

nonisolated enum Log {
    static let pipeline = Logger(subsystem: "com.theoluo.journal", category: "pipeline")
}

nonisolated struct EntryAnalysis: Decodable, Sendable {
    nonisolated struct ThemeRef: Decodable, Sendable {
        let existing_id: String?
        let new_name: String?
        let new_description: String?
    }
    let title: String
    let summary: String
    let highlights: [String]
    let themes: [ThemeRef]
}

/// Everything that happens to an entry after recording stops:
/// transcribe → title, summary, highlights, themes → embeddings → theme notes.
///
/// Progress is written to the entry as it happens, and the UI observes the entry, so nothing polls.
enum Pipeline {
    private static var running: Set<UUID> = []
    /// Entries are worked on a few at a time, so that importing a hundred recordings does not
    /// send a hundred recordings' worth of requests at once. Something the user has just done (a
    /// new recording, Try Again) goes to the front; imports and work resumed at launch queue up
    /// behind, in the order given.
    private static let limit = 2
    private static var active = 0
    private static var waiting: [CheckedContinuation<Void, Never>] = []

    static func start(_ entry: Entry, in context: ModelContext, behindOthers: Bool = false) {
        let id = entry.id
        guard running.insert(id).inserted else { return }
        Task {
            await takeTurn(atFront: !behindOthers)
            // Gives the work a short grace period if the user locks the phone straight after recording.
            let background = UIApplication.shared.beginBackgroundTask(withName: "Process entry")
            if isAlive(entry) {
                await process(entry, in: context)
            }
            running.remove(id)
            UIApplication.shared.endBackgroundTask(background)
            passTurn()
        }
    }

    private static func takeTurn(atFront: Bool) async {
        if active < limit {
            active += 1
        } else {
            await withCheckedContinuation { atFront ? waiting.insert($0, at: 0) : waiting.append($0) }
        }
    }

    private static func passTurn() {
        if waiting.isEmpty {
            active -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }

    /// Runs the pipeline again. With `retranscribe`, the existing transcript is discarded first.
    static func reprocess(_ entry: Entry, retranscribe: Bool, in context: ModelContext) {
        if retranscribe {
            entry.transcript = ""
            entry.segments = []
        }
        entry.status = entry.transcript.isEmpty ? .transcribing : .analyzing
        entry.errorMessage = nil
        start(entry, in: context)
    }

    /// Picks up entries whose processing was cut short by the app being closed, and embeds any
    /// finished entry that is not yet searchable.
    static func resumeUnfinished(in context: ModelContext) {
        // A device running the sample journal may have a real key in its Keychain.
        guard !Launch.isDemo, AppConfig.hasAPIKey else { return }
        // Oldest first, so that themes take shape in the order things happened.
        let entries = (try? context.fetch(FetchDescriptor<Entry>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        for entry in entries {
            if entry.isProcessing {
                start(entry, in: context, behindOthers: true)
            } else if entry.status == .ready, entry.passages.isEmpty, !entry.transcript.isEmpty {
                Task {
                    guard let client = try? OpenAIClient.current() else { return }
                    await embed(entry, client: client, in: context)
                }
            }
        }
    }

    private static func isAlive(_ entry: Entry) -> Bool {
        entry.modelContext != nil && !entry.isDeleted
    }

    static func process(_ entry: Entry, client: OpenAIClient? = nil, in context: ModelContext) async {
        do {
            let client = try client ?? OpenAIClient.current()

            if entry.transcript.isEmpty {
                entry.status = .transcribing
                let transcript = try await Transcriber.transcribe(entry.audioURL, client: client, model: AppConfig.transcriptionModel)
                guard isAlive(entry) else { return }
                guard !transcript.text.isEmpty else {
                    throw AppError(message: "No speech was detected in this recording.")
                }
                entry.transcript = transcript.text
                entry.segments = transcript.segments
            }

            entry.status = .analyzing
            try? context.save()
            try await analyze(entry, client: client, in: context)
            guard isAlive(entry) else { return }
            entry.status = .ready
            entry.errorMessage = nil
            try? context.save()

            // The entry is usable now. What follows makes it searchable and updates its themes.
            await embed(entry, client: client, in: context)
            guard isAlive(entry) else { return }
            for theme in entry.themes {
                await refreshSummary(of: theme, client: client, in: context)
            }
        } catch {
            Log.pipeline.error("Processing failed: \(error.localizedDescription, privacy: .public)")
            guard isAlive(entry) else { return }
            entry.status = .failed
            entry.errorMessage = error.localizedDescription
            try? context.save()
        }
    }

    // MARK: Title, summary, highlights, themes

    private static func analyze(_ entry: Entry, client: OpenAIClient, in context: ModelContext) async throws {
        let themes = (try? context.fetch(FetchDescriptor<Theme>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let catalog = themes.enumerated()
            .map { "t\($0.offset + 1): \($0.element.name). \($0.element.detail)" }
            .joined(separator: "\n")
        let user = """
        Existing themes:
        \(catalog.isEmpty ? "(none yet)" : catalog)

        Recorded: \(entry.createdAt.formatted(date: .complete, time: .shortened))

        Transcript:
        \(entry.transcript)
        """

        let analysis = try await client.respondJSON(
            EntryAnalysis.self, model: AppConfig.fastModel, system: Prompts.analysis, user: user,
            schemaName: "entry_analysis", schema: Prompts.analysisSchema
        )
        guard isAlive(entry) else { return }

        if entry.title.isEmpty {
            entry.title = analysis.title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        entry.summary = analysis.summary.trimmingCharacters(in: .whitespacesAndNewlines)

        let previous = entry.highlights
        entry.highlights.removeAll()
        previous.forEach(context.delete)
        let segments = entry.segments
        for quote in analysis.highlights.prefix(3) where !quote.isEmpty {
            entry.highlights.append(Highlight(quote: quote, start: TextTools.startTime(of: quote, in: segments)))
        }

        var assigned: [Theme] = []
        for reference in analysis.themes.prefix(3) {
            var theme: Theme?
            if let id = reference.existing_id, id.hasPrefix("t"), let number = Int(id.dropFirst()), themes.indices.contains(number - 1) {
                theme = themes[number - 1]
            } else if let name = reference.new_name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                // The model sometimes proposes a "new" theme that already exists under the same name.
                theme = (themes + assigned).first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                if theme == nil {
                    let created = Theme(name: name, detail: reference.new_description ?? "")
                    context.insert(created)
                    theme = created
                }
            }
            if let theme, !assigned.contains(where: { $0.id == theme.id }) {
                assigned.append(theme)
            }
        }
        entry.themes = assigned
        for theme in assigned where entry.createdAt > theme.updatedAt {
            theme.updatedAt = entry.createdAt
        }
    }

    // MARK: Search

    private static func embed(_ entry: Entry, client: OpenAIClient, in context: ModelContext) async {
        let drafts = TextTools.passages(from: entry.segments, transcript: entry.transcript)
        guard !drafts.isEmpty else { return }
        let heading = "\(entry.createdAt.formatted(date: .abbreviated, time: .omitted)), \(entry.displayTitle)"
        do {
            let vectors = try await client.embed(drafts.map { "\(heading)\n\($0.text)" }, model: AppConfig.embeddingModel)
            guard isAlive(entry), vectors.count == drafts.count else { return }
            let previous = entry.passages
            entry.passages.removeAll()
            previous.forEach(context.delete)
            for (draft, vector) in zip(drafts, vectors) {
                entry.passages.append(Passage(text: draft.text, start: draft.start, embedding: vector))
            }
            try? context.save()
        } catch {
            // Not fatal: the entry stays readable and is embedded on the next launch.
            Log.pipeline.error("Embedding failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Theme notes

    static func refreshSummary(of theme: Theme, in context: ModelContext) async {
        guard let client = try? OpenAIClient.current() else { return }
        await refreshSummary(of: theme, client: client, in: context)
    }

    private static func refreshSummary(of theme: Theme, client: OpenAIClient, in context: ModelContext) async {
        let entries = theme.entries
            .filter { $0.status == .ready && !$0.summary.isEmpty }
            .sorted { $0.createdAt < $1.createdAt }
            .suffix(40)
        guard !entries.isEmpty else { return }

        let listing = entries
            .map { "\($0.createdAt.formatted(date: .abbreviated, time: .omitted)): \($0.displayTitle)\n\($0.summary)" }
            .joined(separator: "\n\n")
        let user = """
        Theme: \(theme.name)
        What belongs here: \(theme.detail)

        Entries, oldest first:

        \(listing)
        """
        do {
            let note = try await client.respondText(model: AppConfig.deepModel, system: Prompts.themeSummary, user: user)
            guard theme.modelContext != nil, !theme.isDeleted else { return }
            theme.summary = note
            try? context.save()
        } catch {
            Log.pipeline.error("Theme note failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension Entry {
    /// Removes the entry, its recording, and anything playing from it.
    @MainActor func delete(from context: ModelContext, player: Player) {
        if player.entry?.id == id { player.stop() }
        try? FileManager.default.removeItem(at: audioURL)
        context.delete(self)
    }
}
