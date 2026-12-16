import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import Aside

/// Answers OpenAI requests locally, in the shapes the API documents, so the whole pipeline can run
/// without a key. It checks our parsing and bookkeeping, not the live service.
nonisolated final class StubOpenAI: URLProtocol, @unchecked Sendable {
    static let transcript = "So the offer came through this morning and seeing the number made it real. I think I already know what I want and I am looking for permission."
    static let quote = "I think I already know what I want and I am looking for permission."

    static func client(failing: Bool = false) -> OpenAIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubOpenAI.self]
        return OpenAIClient(baseURL: URL(string: "https://test.invalid")!, session: URLSession(configuration: configuration)) { ["X-Aside-App": failing ? "invalid" : "fixture"] }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let (status, contentType, body) = Self.respond(to: request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func respond(to request: URLRequest) -> (Int, String, String) {
        if request.value(forHTTPHeaderField: "X-Aside-App") == "invalid" {
            return (401, "application/json", #"{"error": {"message": "Couldn’t verify your App Store purchase."}}"#)
        }
        let body = request.bodyText
        switch request.url?.lastPathComponent {
        case "transcriptions":
            return (200, "application/json", json(["text": transcript, "languages": [["code": "en"]]]))
        case "embeddings":
            let object = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]
            let count = (object?["input"] as? [String])?.count ?? 0
            var vector = [Double](repeating: 0, count: OpenAIClient.embeddingDimensions)
            vector[0] = 1
            return (200, "application/json", json(["data": (0..<count).map { ["index": $0, "embedding": vector] }]))
        case "responses" where body.contains("\"stream\":true"):
            let events = [
                #"{"type":"response.created"}"#,
                #"{"type":"response.output_text.delta","delta":"You said you were looking for permission "}"#,
                #"{"type":"response.output_text.delta","delta":"to take it.\nENT"}"#,
                #"{"type":"response.output_text.delta","delta":"RIES: 1"}"#,
                #"{"type":"response.completed"}"#,
            ]
            return (200, "text/event-stream", events.map { "event: message\ndata: \($0)\n\n" }.joined())
        case "responses" where body.contains("json_schema"):
            // File under the existing theme when one is offered, otherwise propose it.
            let theme: [String: Any] = body.contains("t1: Job Search")
                ? ["existing_id": "t1", "new_name": NSNull(), "new_description": NSNull()]
                : ["existing_id": NSNull(), "new_name": "Job Search", "new_description": "Offers and interviews."]
            let analysis = json([
                "title": "Deciding on the offer", "summary": "The offer arrived and you already know what you want.",
                "highlights": [quote], "themes": [theme],
            ])
            return (200, "application/json", envelope(analysis))
        case "responses":
            return (200, "application/json", envelope("You have an offer in hand and are close to deciding."))
        default:
            return (404, "application/json", #"{"error": {"message": "Unexpected request."}}"#)
        }
    }

    private static func envelope(_ text: String) -> String {
        json([
            "status": "completed",
            "output": [
                ["type": "reasoning", "summary": []],
                ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": text]]],
            ],
        ])
    }

    private static func json(_ object: Any) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }
}

private extension URLRequest {
    /// The request body as text. URLSession hands protocols the body as a stream.
    nonisolated var bodyText: String {
        if let httpBody { return String(decoding: httpBody, as: UTF8.self) }
        guard let stream = httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Writes an AAC file: `tone` seconds of sound then `silence` seconds of quiet, repeated to `seconds`.
func makeRecording(at url: URL, seconds: Int, tone: Int = 18, silence: Int = 2) throws {
    let sampleRate = 44_100.0
    let file = try AVAudioFile(forWriting: url, settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
    ])
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(sampleRate)))
    for second in 0..<seconds {
        buffer.frameLength = buffer.frameCapacity
        let samples = try #require(buffer.floatChannelData?[0])
        let isTone = second % (tone + silence) < tone
        for index in 0..<Int(buffer.frameLength) {
            samples[index] = isTone ? 0.5 * sin(Float(index) * 2 * .pi * 220 / Float(sampleRate)) : 0
        }
        try file.write(from: buffer)
    }
}

@Suite(.serialized)
struct PipelineTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        let schema = Schema(JournalSchema.models)
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        try FileManager.default.createDirectory(at: Recordings.directory, withIntermediateDirectories: true)
    }

    func makeEntry(seconds: Int = 8) throws -> Entry {
        let entry = Entry(fileName: "test-\(UUID().uuidString).m4a", duration: Double(seconds), waveform: [])
        try makeRecording(at: entry.audioURL, seconds: seconds)
        context.insert(entry)
        return entry
    }

    @Test func `a recording becomes a titled, summarised, themed, searchable entry`() async throws {
        let entry = try makeEntry()
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }

        await Pipeline.process(entry, client: StubOpenAI.client(), in: context)

        #expect(entry.status == .ready)
        #expect(entry.errorMessage == nil)
        #expect(entry.transcript == StubOpenAI.transcript)
        #expect(entry.title == "Deciding on the offer")
        #expect(entry.summary == "The offer arrived and you already know what you want.")
        #expect(entry.segments.count == 2)

        let highlight = try #require(entry.highlights.first)
        #expect(entry.highlights.count == 1)
        #expect(highlight.quote == StubOpenAI.quote)
        let start = try #require(highlight.start)
        #expect(start > 1 && start < 8, "the quote is the second sentence, so it starts partway through")

        let theme = try #require(entry.themes.first)
        #expect(theme.name == "Job Search")
        #expect(theme.detail == "Offers and interviews.")
        #expect(theme.summary == "You have an offer in hand and are close to deciding.")

        #expect(entry.passages.count == 1)
        #expect(entry.passages.first?.embedding.count == OpenAIClient.embeddingDimensions * MemoryLayout<Float>.size)
    }

    @Test func `a second entry joins the existing theme instead of creating a duplicate`() async throws {
        let first = try makeEntry()
        let second = try makeEntry()
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0.audioURL) } }

        await Pipeline.process(first, client: StubOpenAI.client(), in: context)
        await Pipeline.process(second, client: StubOpenAI.client(), in: context)

        let themes = try context.fetch(FetchDescriptor<Theme>())
        #expect(themes.count == 1)
        #expect(themes.first?.entries.count == 2)
        #expect(second.themes.first?.id == first.themes.first?.id)
    }

    @Test func `processing again keeps a renamed title and replaces highlights`() async throws {
        let entry = try makeEntry()
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        await Pipeline.process(entry, client: StubOpenAI.client(), in: context)

        entry.title = "My own title"
        await Pipeline.process(entry, client: StubOpenAI.client(), in: context)

        #expect(entry.title == "My own title")
        #expect(entry.highlights.count == 1)
        #expect(entry.passages.count == 1)
        #expect(try context.fetch(FetchDescriptor<Highlight>()).count == 1)
    }

    @Test func `an API error is kept on the entry and the recording survives`() async throws {
        let entry = try makeEntry()
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }

        await Pipeline.process(entry, client: StubOpenAI.client(failing: true), in: context)

        #expect(entry.status == .failed)
        #expect(entry.errorMessage == "Couldn’t verify your App Store purchase.")
        #expect(FileManager.default.fileExists(atPath: entry.audioURL.path))
    }

    @Test func `a failed retranscription preserves the previous text and timings`() async throws {
        let entry = try makeEntry()
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        entry.transcript = "Original transcript"
        entry.segments = [Segment(start: 0, end: 1.5, text: entry.transcript)]
        let original = entry.segments
        entry.status = .transcribing
        await Pipeline.process(entry, client: StubOpenAI.client(failing: true), in: context)
        #expect(entry.status == .failed)
        #expect(entry.transcript == "Original transcript")
        #expect(entry.segments == original)

        entry.status = .transcribing
        await Pipeline.process(entry, client: StubOpenAI.client(), in: context)
        #expect(entry.status == .ready)
        #expect(entry.transcript == StubOpenAI.transcript)
        #expect(entry.segments != original)
    }

    @Test func `saved recordings can remain local without being marked failed`() async throws {
        let recording = Recording(fileName: "test.m4a", duration: 5, waveform: [0.4])
        let local = recording.journalEntry(process: false)
        context.insert(local)
        try context.save()
        await Pipeline.process(local, client: StubOpenAI.client(), in: context)
        #expect(local.status == .local)
        #expect(!local.isProcessing)
        #expect(local.errorMessage == nil)
        #expect(recording.journalEntry(process: true).status == .transcribing)

        let short = Recording(fileName: "brief.m4a", duration: 0.6, waveform: [0.3])
        let kept = short.journalEntry(process: true)
        #expect(kept.status == .local)
        #expect(kept.audioFileName == short.fileName)
        #expect(kept.duration == 0.6)
    }

    @Test func `a long recording is transcribed in pieces with timings in each`() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "long-\(UUID().uuidString).m4a")
        try makeRecording(at: url, seconds: 50)
        defer { try? FileManager.default.removeItem(at: url) }

        let transcript = try await Transcriber.transcribe(url, client: StubOpenAI.client(), model: "gpt-transcribe")

        // Two pieces, each answered with the same two-sentence stub.
        #expect(transcript.segments.count == 4)
        #expect(transcript.text == StubOpenAI.transcript + " " + StubOpenAI.transcript)
        #expect(transcript.segments[0].start < 1)
        #expect(transcript.segments[2].start > 18, "the third sentence belongs to the second piece")
        #expect(transcript.segments == transcript.segments.sorted { $0.start < $1.start })
    }

    @Test func `asking streams a reply and keeps the entries it named`() async throws {
        let entry = try makeEntry()
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        await Pipeline.process(entry, client: StubOpenAI.client(), in: context)

        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client())

        let turn = try #require(session.turns.first)
        #expect(turn.error == nil)
        #expect(!turn.isLoading)
        #expect(turn.answer == "You said you were looking for permission to take it.")
        #expect(turn.entries.map(\.id) == [entry.id])
    }

    @Test func `a failed question says why and can be told apart from a reply`() async throws {
        let entry = try makeEntry()
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        await Pipeline.process(entry, client: StubOpenAI.client(), in: context)

        let session = AskSession()
        await session.ask("What did I decide?", in: context, client: StubOpenAI.client(failing: true))

        let turn = try #require(session.turns.first)
        #expect(turn.error == "Couldn’t verify your App Store purchase.")
        #expect(turn.answer.isEmpty)
        #expect(!turn.isLoading)
        #expect(!session.isBusy)
    }

    @Test func `asking an empty journal explains why instead of calling the API`() async {
        let session = AskSession()
        await session.ask("Anything?", in: context, client: StubOpenAI.client())
        #expect(session.turns.first?.error?.contains("nothing to search") == true)
    }
}
