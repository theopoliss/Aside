import Accelerate
import AVFoundation

/// Loudness analysis of a recording: waveform peaks, where the pauses are, and estimated sentence timings.
nonisolated enum AudioAnalysis {
    /// Seconds covered by one level sample.
    static let frame: Double = 0.05

    /// Maps decibels (0 = full scale) onto 0...1 over a 50 dB range.
    static func normalise(db: Float) -> Float {
        min(1, max(0, (db + 50) / 50))
    }

    /// Loudness of the file, one value per `frame`.
    @concurrent static func levels(of url: URL) async throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let window = max(1, Int(format.sampleRate * frame))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(window * 200)) else { return [] }

        var levels: [Float] = []
        levels.reserveCapacity(Int(file.length) / window + 1)
        while file.framePosition < file.length {
            try file.read(into: buffer)
            let count = Int(buffer.frameLength)
            guard count > 0, let samples = buffer.floatChannelData?[0] else { break }
            var offset = 0
            while offset < count {
                let length = min(window, count - offset)
                var rms: Float = 0
                vDSP_rmsqv(samples + offset, 1, &rms, vDSP_Length(length))
                levels.append(normalise(db: 20 * log10(max(rms, 1e-7))))
                offset += length
            }
        }
        return levels
    }

    /// Reduces a level track to a fixed number of bars for display.
    static func waveform(from levels: [Float], bars: Int = 110) -> [Float] {
        guard !levels.isEmpty else { return [] }
        let bucket = Double(levels.count) / Double(bars)
        return (0..<bars).map { index in
            let lower = Int(Double(index) * bucket)
            let upper = max(lower + 1, min(levels.count, Int(Double(index + 1) * bucket)))
            return lower < levels.count ? (levels[lower..<upper].max() ?? 0) : 0
        }
    }

    /// The level below which a frame counts as a pause: 15 dB under the recording's typical speech level.
    static func speechThreshold(_ levels: [Float]) -> Float {
        guard !levels.isEmpty else { return 0 }
        let sorted = levels.sorted()
        let typicalSpeech = sorted[Int(Double(sorted.count - 1) * 0.9)]
        return max(0.05, typicalSpeech - 0.3)
    }

    /// Splits the recording into pieces of roughly `minLength`...`maxLength` seconds, cutting in the
    /// longest pause available so that words are not split across pieces.
    static func planChunks(levels: [Float], minLength: Double = 15, maxLength: Double = 35) -> [Range<Double>] {
        let duration = Double(levels.count) * frame
        guard duration > maxLength else { return [0..<duration] }

        let threshold = speechThreshold(levels)
        var cuts: [Double] = [0]
        var position = 0.0
        while duration - position > maxLength {
            let lower = Int((position + minLength) / frame)
            let upper = min(levels.count, Int((position + maxLength) / frame))

            var longest: (start: Int, length: Int)?
            var runStart: Int?
            for index in lower..<upper {
                if levels[index] < threshold {
                    if runStart == nil { runStart = index }
                } else if let start = runStart {
                    if index - start > (longest?.length ?? 0) { longest = (start, index - start) }
                    runStart = nil
                }
            }
            if let start = runStart, upper - start > (longest?.length ?? 0) { longest = (start, upper - start) }

            let cutFrame: Int
            if let longest, longest.length >= 4 {
                cutFrame = longest.start + longest.length / 2
            } else {
                // No real pause in range: cut at the quietest moment instead.
                cutFrame = (lower..<upper).min { levels[$0] < levels[$1] } ?? upper - 1
            }
            position = Double(cutFrame) * frame
            cuts.append(position)
        }
        if duration - position < 3, cuts.count > 1 { cuts.removeLast() }
        cuts.append(duration)
        return zip(cuts, cuts.dropFirst()).map { $0..<$1 }
    }

    /// Whether a stretch of the recording contains enough sound to be worth transcribing.
    static func hasSpeech(in range: Range<Double>, levels: [Float], threshold: Float) -> Bool {
        let lower = max(0, Int(range.lowerBound / frame))
        let upper = min(levels.count, Int(range.upperBound / frame))
        guard lower < upper else { return true }
        return levels[lower..<upper].count { $0 >= threshold } >= 6
    }

    /// Writes one stretch of the recording to its own file.
    static func export(_ url: URL, range: Range<Double>, to destination: URL) async throws {
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetAppleM4A) else {
            throw AppError(message: "Could not prepare the recording for transcription.")
        }
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: range.lowerBound, preferredTimescale: 44_100),
            end: CMTime(seconds: range.upperBound, preferredTimescale: 44_100)
        )
        try await session.export(to: destination, as: .m4a)
    }

    /// Rewrites a whole audio file as AAC in an .m4a file, the form the app records in.
    static func convert(_ url: URL, to destination: URL) async throws {
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetAppleM4A) else {
            throw AppError(message: "Could not read this audio file.")
        }
        try await session.export(to: destination, as: .m4a)
    }

    /// Splits a piece's text into sentences and spreads them across the spoken part of the piece in
    /// proportion to their length. Timings are estimates, bounded by the piece they belong to.
    static func segments(for text: String, in range: Range<Double>, levels: [Float], threshold: Float) -> [Segment] {
        let sentences = splitSentences(text)
        guard !sentences.isEmpty else { return [] }

        var start = range.lowerBound
        var end = range.upperBound
        let lower = max(0, Int(range.lowerBound / frame))
        let upper = min(levels.count, Int(range.upperBound / frame))
        if lower < upper {
            if let first = (lower..<upper).first(where: { levels[$0] >= threshold }) { start = Double(first) * frame }
            if let last = (lower..<upper).last(where: { levels[$0] >= threshold }) { end = Double(last + 1) * frame }
        }
        if end <= start {
            start = range.lowerBound
            end = range.upperBound
        }

        let total = Double(sentences.reduce(0) { $0 + $1.count })
        var cursor = start
        return sentences.map { sentence in
            let span = (end - start) * Double(sentence.count) / total
            defer { cursor += span }
            return Segment(start: cursor, end: cursor + span, text: sentence)
        }
    }

    /// Sentences, with fragments shorter than 40 characters folded into a neighbour.
    static func splitSentences(_ text: String) -> [String] {
        var pieces: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { substring, _, _, _ in
            if let sentence = substring?.trimmingCharacters(in: .whitespacesAndNewlines), !sentence.isEmpty {
                pieces.append(sentence)
            }
        }
        var merged: [String] = []
        var pending = ""
        for piece in pieces {
            pending = pending.isEmpty ? piece : pending + " " + piece
            if pending.count >= 40 {
                merged.append(pending)
                pending = ""
            }
        }
        if !pending.isEmpty {
            if merged.isEmpty { merged.append(pending) } else { merged[merged.count - 1] += " " + pending }
        }
        return merged
    }
}
