import AVFoundation
import Foundation
import Testing
@testable import Aside

/// Twenty level samples per second, as `AudioAnalysis` produces.
private func levels(seconds: Double, speech: Float = 0.7) -> [Float] {
    [Float](repeating: speech, count: Int(seconds / AudioAnalysis.frame))
}

struct ChunkPlanningTests {
    @Test func `a short recording is sent as one piece`() {
        let chunks = AudioAnalysis.planChunks(levels: levels(seconds: 20))
        #expect(chunks == [0..<20])
    }

    @Test func `cuts land inside pauses and cover the whole recording`() {
        var track = levels(seconds: 100)
        // A one-second pause every 20 seconds.
        for pause in stride(from: 400, to: 2000, by: 400) {
            for index in pause..<(pause + 20) { track[index] = 0.1 }
        }
        let chunks = AudioAnalysis.planChunks(levels: track)

        #expect(chunks.first?.lowerBound == 0)
        #expect(chunks.last?.upperBound == 100)
        for (earlier, later) in zip(chunks, chunks.dropFirst()) {
            #expect(earlier.upperBound == later.lowerBound)
        }
        for chunk in chunks.dropLast() {
            #expect(track[Int(chunk.upperBound / AudioAnalysis.frame)] < 0.4, "cut at \(chunk.upperBound)s is not in a pause")
        }
        for chunk in chunks {
            #expect(chunk.upperBound - chunk.lowerBound <= 38)
        }
    }

    @Test func `speech without pauses is still cut into bounded pieces`() {
        let track = (0..<2400).map { Float(0.6 + 0.2 * sin(Double($0) / 37)) }
        let chunks = AudioAnalysis.planChunks(levels: track)
        #expect(chunks.count >= 3)
        for chunk in chunks.dropLast() {
            let length = chunk.upperBound - chunk.lowerBound
            #expect(length >= 15 && length <= 35)
        }
    }

    @Test func `a short tail joins the previous piece`() {
        let chunks = AudioAnalysis.planChunks(levels: levels(seconds: 36))
        #expect(chunks.count <= 2)
        #expect(chunks.allSatisfy { $0.upperBound - $0.lowerBound >= 3 })
    }
}

struct SegmentTimingTests {
    @Test func `sentences are spread across the spoken part of their piece`() {
        // Piece runs 10 to 30 seconds; speech only between 12 and 28.
        var track = levels(seconds: 40, speech: 0.1)
        for index in 240..<560 { track[index] = 0.7 }
        let text = "This first sentence is comfortably longer than forty characters. This second sentence is also comfortably longer than forty."
        let segments = AudioAnalysis.segments(for: text, in: 10..<30, levels: track, threshold: 0.4)

        #expect(segments.count == 2)
        #expect(abs(segments[0].start - 12) < 0.1)
        #expect(abs(segments[1].end - 28) < 0.1)
        #expect(segments[0].end == segments[1].start)
    }

    @Test func `fragments fold into a neighbouring sentence`() {
        let sentences = AudioAnalysis.splitSentences("Okay. So. The offer came through this morning and I have a week to answer. Right.")
        #expect(sentences.count == 1)
        #expect(sentences[0].hasPrefix("Okay. So."))
        #expect(sentences[0].hasSuffix("Right."))
    }

    @Test func `empty text gives no segments`() {
        #expect(AudioAnalysis.segments(for: "  ", in: 0..<10, levels: [], threshold: 0).isEmpty)
    }
}

struct QuoteLocationTests {
    private let segments = [
        Segment(start: 0, end: 10, text: "So the offer came through this morning, and seeing the number made it real."),
        Segment(start: 10, end: 20, text: "What I keep coming back to is not the job at all."),
        Segment(start: 20, end: 30, text: "It is the move, and being a flight away from Mum."),
    ]

    @Test func `finds a quote despite punctuation and capitalisation`() throws {
        let start = try #require(TextTools.startTime(of: "what i keep coming back to — is not the job, at all", in: segments))
        #expect(start >= 9 && start <= 10.5)
    }

    @Test func `finds a quote that starts mid-segment and runs into the next`() throws {
        let start = try #require(TextTools.startTime(of: "not the job at all. It is the move, and being a flight away", in: segments))
        #expect(start > 13 && start < 20)
    }

    @Test func `a quote that is not in the transcript has no time`() {
        #expect(TextTools.startTime(of: "I decided to turn the offer down entirely", in: segments) == nil)
    }
}

struct PassageTests {
    @Test func `passages keep the start time of their first segment`() {
        let sentence = String(repeating: "word ", count: 50)
        let segments = (0..<6).map { Segment(start: Double($0) * 20, end: Double($0 + 1) * 20, text: sentence) }
        let passages = TextTools.passages(from: segments, transcript: "")

        #expect(passages.count == 2)
        #expect(passages[0].start == 0)
        #expect(passages[1].start == 60)
    }

    @Test func `similarity of packed unit vectors is their cosine`() {
        let a: [Float] = [1, 0, 0]
        #expect(TextTools.similarity(a, [Float]([1, 0, 0]).packed) == 1)
        #expect(TextTools.similarity(a, [Float]([0, 1, 0]).packed) == 0)
        #expect(TextTools.similarity(a, [Float]([1, 0]).packed) == -1)
    }
}

/// Runs the real audio path on a generated file: bursts of tone separated by silence.
struct AudioFileTests {
    @Test func `levels, chunk plan, and export agree with the audio`() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "audio-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "source.m4a")

        // 50 seconds: 18 s of tone then 2 s of silence, repeated.
        let sampleRate = 44_100.0
        do {
            let file = try AVAudioFile(forWriting: source, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
            ])
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(sampleRate)))
            for second in 0..<50 {
                buffer.frameLength = buffer.frameCapacity
                let samples = try #require(buffer.floatChannelData?[0])
                let isTone = second % 20 < 18
                for index in 0..<Int(buffer.frameLength) {
                    samples[index] = isTone ? 0.5 * sin(Float(index) * 2 * .pi * 220 / Float(sampleRate)) : 0
                }
                try file.write(from: buffer)
            }
        }

        let track = try await AudioAnalysis.levels(of: source)
        #expect(abs(Double(track.count) * AudioAnalysis.frame - 50) < 1)
        #expect(track[100] > 0.7, "five seconds in should be loud")
        #expect(track[380] < 0.2, "nineteen seconds in should be silent")

        let chunks = AudioAnalysis.planChunks(levels: track)
        #expect(chunks.count == 2)
        let cut = try #require(chunks.first?.upperBound)
        #expect(cut > 18 && cut < 20, "the cut should fall in the first silence, got \(cut)")

        let piece = folder.appending(path: "piece.m4a")
        try await AudioAnalysis.export(source, range: chunks[0], to: piece)
        let exported = try AVAudioFile(forReading: piece)
        let exportedSeconds = Double(exported.length) / exported.processingFormat.sampleRate
        #expect(abs(exportedSeconds - cut) < 0.3)
    }
}
