#if DEBUG
import Foundation
import SwiftData

/// Sample journal used with the `-demo` launch argument. It lives in memory only and has no audio.
enum DemoData {
    static func seed(into context: ModelContext) {
        let day: TimeInterval = 24 * 3600
        let now = Date.now

        let work = Theme(name: "Job Search", detail: "Interviews, offers, and deciding whether to leave the current job.", createdAt: now - 40 * day)
        work.summary = "You have an offer from the Berlin team and a week to answer. Two months ago this was a vague itch to leave; it turned concrete after the October reorg, and the open question now is less about the role than about moving."
        let running = Theme(name: "Marathon Training", detail: "Training runs, injuries, and the spring marathon.", createdAt: now - 30 * day)
        running.summary = "You are back to four runs a week after the calf strain, and the long run reached 24 km on Sunday. You said you would book a physio check before adding speed work, and have not yet."
        let family = Theme(name: "Mum's Move", detail: "Helping Mum sell the house and settle into the new flat.", createdAt: now - 20 * day)
        family.summary = "The house sale completed and the move is set for the 6th. You are relieved it is happening, and still uneasy about how quiet she has been about leaving the garden."
        [work, running, family].forEach(context.insert)

        let samples: [(daysAgo: Double, duration: Double, title: String, summary: String, transcript: String, quotes: [String], themes: [Theme], status: EntryStatus)] = [
            (0.1, 34, "", "", "", [], [], .transcribing),
            (1, 312, "Deciding whether to take the Berlin job",
             "The offer came through this morning and you have a week to answer. The work itself excites you more than anything has in a year, but you keep circling back to what moving would mean for being near Mum. You want to talk to Dana before deciding anything.",
             "So the offer came through this morning. I knew it was coming but seeing the actual number made it real. The work is the most interesting thing anyone has put in front of me in about a year, honestly. What I keep coming back to is not the job at all. It is the move. If I go, I am a flight away from Mum right when she is settling into the flat. I do not want to decide this alone in my head at midnight, so I am going to call Dana tomorrow and just talk it through. I think I already know what I want and I am looking for permission.",
             ["I think I already know what I want and I am looking for permission.", "What I keep coming back to is not the job at all. It is the move."],
             [work, family], .ready),
            (3, 188, "Long run back to twenty-four kilometres",
             "First long run past 20 km since the calf strain, and it held. You felt slow for the first hour and then settled. You want a physio check before adding any speed work.",
             "Twenty-four kilometres this morning and the calf held the whole way. I felt slow for the first hour, properly sluggish, and then somewhere around the river it just settled. I am not going to add speed work until someone has looked at it though. I keep saying I will book the physio and then not doing it.",
             ["I keep saying I will book the physio and then not doing it."],
             [running], .ready),
            (6, 421, "Mum went quiet about the garden",
             "The sale completed and the move is booked for the 6th. Mum was upbeat about the flat but changed the subject each time the garden came up. You are relieved and uneasy at once.",
             "The sale completed on Friday, which is a relief I did not know I was holding. Mum sounded upbeat about the flat, she has already picked where the armchair goes. But every time the garden came up she changed the subject. Thirty years of that garden. I do not think she is fine about it and I do not think she wants me to notice.",
             ["I do not think she is fine about it and I do not think she wants me to notice."],
             [family], .ready),
            (12, 96, "Second interview went better than expected",
             "The second-round interview felt like a conversation rather than a test. You left thinking you would actually enjoy working with them.",
             "Second interview today. It felt like a conversation, not a test. They asked what I would change about how we ship and I just told them. I walked out thinking I would actually like working with these people, which I did not expect.",
             ["I walked out thinking I would actually like working with these people, which I did not expect."],
             [work], .ready),
            (38, 152, "A failed upload on the train",
             "", "", [], [], .failed),
        ]

        var entries: [String: Entry] = [:]
        for sample in samples {
            let waveform = (0..<110).map { index in
                Float(0.25 + 0.55 * abs(sin(Double(index) * 0.37 + sample.daysAgo)) * (index % 9 == 0 ? 0.3 : 1))
            }
            let entry = Entry(fileName: "demo.m4a", duration: sample.duration, waveform: waveform, createdAt: now - sample.daysAgo * day)
            context.insert(entry)
            entry.title = sample.title
            entry.summary = sample.summary
            entry.transcript = sample.transcript
            entry.status = sample.status
            if sample.status == .failed {
                entry.errorMessage = "The network connection was lost."
            }

            let sentences = AudioAnalysis.splitSentences(sample.transcript)
            if !sentences.isEmpty {
                let total = Double(sentences.reduce(0) { $0 + $1.count })
                var cursor = 0.0
                entry.segments = sentences.map { sentence in
                    let span = sample.duration * Double(sentence.count) / total
                    defer { cursor += span }
                    return Segment(start: cursor, end: cursor + span, text: sentence)
                }
            }
            let segments = entry.segments
            for quote in sample.quotes {
                entry.highlights.append(Highlight(quote: quote, start: TextTools.startTime(of: quote, in: segments)))
            }
            entry.themes = sample.themes
            for theme in sample.themes where entry.createdAt > theme.updatedAt {
                theme.updatedAt = entry.createdAt
            }
            entries[sample.title] = entry
        }

        let conversations: [(daysAgo: Double, turns: [(question: String, answer: String, entries: [String])])] = [
            (0.2, [
                ("How did the interviews go?",
                 "Better than you expected. After the second round you said it felt like a conversation, not a test, and that you walked out thinking you would actually like working with these people.\n\nThe offer followed about ten days later.",
                 ["Second interview went better than expected", "Deciding whether to take the Berlin job"]),
                ("Did I say what I told them?",
                 "Only one thing: they asked what you would change about how your team ships, and you just told them.",
                 ["Second interview went better than expected"]),
            ]),
            (5, [
                ("What worries me about Mum's move?",
                 "Mostly the garden. The sale and the flat seem fine, and she has already picked where the armchair goes, but she changed the subject every time the garden came up. You said you don't think she is fine about leaving it, and that she doesn't want you to notice.",
                 ["Mum went quiet about the garden"]),
            ]),
        ]
        for sample in conversations {
            let conversation = Conversation(title: sample.turns[0].question, createdAt: now - sample.daysAgo * day)
            context.insert(conversation)
            for (index, turn) in sample.turns.enumerated() {
                conversation.turns.append(ConversationTurn(
                    question: turn.question, answer: turn.answer,
                    entryIDs: turn.entries.compactMap { entries[$0]?.id },
                    createdAt: conversation.createdAt + Double(index) * 60
                ))
            }
        }
        try? context.save()
    }

    /// A canned reply about the sample entries, written out a word at a time, so that Ask can be
    /// seen working without an API key.
    static func reply(in context: ModelContext) -> (sources: [AskSource], stream: AsyncThrowingStream<String, Error>) {
        let entries = (try? context.fetch(FetchDescriptor<Entry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        let sources = entries.filter { $0.status == .ready }.enumerated().map { AskSource(number: $0.offset + 1, entry: $0.element) }
        let text = """
        Two things keep coming up.

        - **Booking the physio.** After the long run a few days ago you said you keep meaning to and then not doing it, and you don't want to add speed work until someone has looked at the calf.
        - **Answering Berlin.** You have a week to reply. Yesterday you said you think you already know what you want and are looking for permission.

        The call with Dana is the one step you did commit to.
        ENTRIES: 2, 1
        """
        let stream = AsyncThrowingStream<String, Error> { continuation in
            let task = Task {
                try? await Task.sleep(for: .milliseconds(700))
                for word in text.split(separator: " ", omittingEmptySubsequences: false) where !Task.isCancelled {
                    continuation.yield(word + " ")
                    try? await Task.sleep(for: .milliseconds(25))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
        return (sources, stream)
    }
}
#endif
