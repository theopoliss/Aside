import Accelerate
import Foundation

/// Finding a quote in a timed transcript, and cutting a transcript into searchable passages.
nonisolated enum TextTools {
    /// Lowercased words with punctuation removed, joined by single spaces.
    static func normalise(_ text: String) -> String {
        text.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
    }

    /// Where a quote begins in the recording, by matching its opening words against the segments.
    /// Returns nil when the quote is not in the transcript.
    static func startTime(of quote: String, in segments: [Segment]) -> Double? {
        guard !segments.isEmpty else { return nil }
        var haystack = ""
        var offsets: [Int] = []
        for segment in segments {
            offsets.append(haystack.utf8.count)
            haystack += normalise(segment.text) + " "
        }

        let words = normalise(quote).split(separator: " ")
        for length in [8, 5, 3] where words.count >= min(length, 3) {
            let needle = words.prefix(length).joined(separator: " ")
            guard !needle.isEmpty, let match = haystack.range(of: needle) else { continue }
            let offset = haystack.utf8.distance(from: haystack.utf8.startIndex, to: match.lowerBound)
            let index = offsets.lastIndex { $0 <= offset } ?? 0
            let segment = segments[index]
            let segmentLength = (index + 1 < offsets.count ? offsets[index + 1] : haystack.utf8.count) - offsets[index]
            let fraction = segmentLength > 0 ? Double(offset - offsets[index]) / Double(segmentLength) : 0
            // Start a moment early so playback does not clip the first word.
            return max(0, segment.start + fraction * (segment.end - segment.start) - 0.75)
        }
        return nil
    }

    /// Groups segments into passages of about 600 characters, keeping each passage's start time.
    static func passages(from segments: [Segment], transcript: String) -> [(text: String, start: Double?)] {
        let pieces: [(text: String, start: Double?)] = segments.isEmpty
            ? AudioAnalysis.splitSentences(transcript).map { ($0, nil) }
            : segments.map { ($0.text, $0.start) }

        var passages: [(text: String, start: Double?)] = []
        var current = ""
        var currentStart: Double?
        for piece in pieces {
            if current.isEmpty { currentStart = piece.start }
            current += current.isEmpty ? piece.text : " " + piece.text
            if current.count >= 600 {
                passages.append((current, currentStart))
                current = ""
            }
        }
        if !current.isEmpty {
            // Fold a short tail into the previous passage rather than embedding a fragment.
            if current.count < 150, !passages.isEmpty {
                passages[passages.count - 1].text += " " + current
            } else {
                passages.append((current, currentStart))
            }
        }
        return passages
    }

    /// Dot product of a query vector with a packed embedding. Embeddings are unit length, so this
    /// is their cosine similarity.
    static func similarity(_ query: [Float], _ packed: Data) -> Float {
        packed.withUnsafeBytes { raw in
            let other = raw.bindMemory(to: Float.self)
            guard other.count == query.count, let base = other.baseAddress else { return -1 }
            var result: Float = 0
            vDSP_dotpr(query, 1, base, 1, &result, vDSP_Length(query.count))
            return result
        }
    }
}
