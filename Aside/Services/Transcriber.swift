import Foundation

nonisolated struct Transcript: Sendable {
    var text: String
    var segments: [Segment]
}

/// Turns a recording into text with timings.
///
/// `gpt-transcribe` returns text only, so timings come from the audio: the recording is cut at
/// pauses into pieces of 15 to 35 seconds, each piece is transcribed on its own, and sentences are
/// placed inside their piece by length. A sentence's start is therefore accurate to a few seconds.
nonisolated enum Transcriber {
    @concurrent static func transcribe(_ url: URL, client: OpenAIClient, model: String) async throws -> Transcript {
        let levels = (try? await AudioAnalysis.levels(of: url)) ?? []
        let chunks = AudioAnalysis.planChunks(levels: levels)
        let threshold = AudioAnalysis.speechThreshold(levels)

        let texts: [String]
        if chunks.count <= 1 {
            texts = [try await client.transcribe(fileURL: url, model: model)]
        } else {
            let folder = FileManager.default.temporaryDirectory.appending(path: "chunks-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }

            texts = try await withThrowingTaskGroup(of: (Int, String).self) { group in
                var results = [String](repeating: "", count: chunks.count)
                var pending = chunks.enumerated().makeIterator()
                var running = 0
                while true {
                    while running < 4, let (index, range) = pending.next() {
                        guard AudioAnalysis.hasSpeech(in: range, levels: levels, threshold: threshold) else { continue }
                        group.addTask {
                            let piece = folder.appending(path: "\(index).m4a")
                            try await AudioAnalysis.export(url, range: range, to: piece)
                            return (index, try await client.transcribe(fileURL: piece, model: model))
                        }
                        running += 1
                    }
                    guard let (index, text) = try await group.next() else { break }
                    results[index] = text
                    running -= 1
                }
                return results
            }
        }

        var segments: [Segment] = []
        for (text, range) in zip(texts, chunks) {
            segments += AudioAnalysis.segments(for: text, in: range, levels: levels, threshold: threshold)
        }
        let text = texts.filter { !$0.isEmpty }.joined(separator: " ")
        return Transcript(text: text, segments: segments)
    }
}
