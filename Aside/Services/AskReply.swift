import Foundation

/// Reads what the model writes in Ask: the reply to show, the entries it says the reply rests on,
/// and the reply's paragraphs and list items.
nonisolated enum AskReply {
    /// The model closes each reply with a line such as `ENTRIES: 3, 1` (see `Prompts.ask`).
    static let marker = "ENTRIES:"

    /// Splits the model's output so far into the text to show and the entry numbers it named.
    /// Safe to call on a reply that is still streaming: a half-written closing line stays hidden.
    static func parse(_ raw: String) -> (text: String, cited: [Int]) {
        var text = raw
        var cited: [Int] = []

        if let range = raw.range(of: marker, options: [.backwards, .caseInsensitive]),
           range.lowerBound == raw.startIndex || raw[raw.index(before: range.lowerBound)].isNewline {
            cited = raw[range.upperBound...].matches(of: /\d+/).compactMap { Int($0.output) }
            text = String(raw[..<range.lowerBound])
        } else {
            let lineStart = raw.lastIndex(where: \.isNewline).map(raw.index(after:)) ?? raw.startIndex
            let lastLine = raw[lineStart...]
            if !lastLine.isEmpty, marker.hasPrefix(lastLine) {
                text = String(raw[..<lineStart])
            }
        }

        // The prompt asks for no citations in the prose. If some appear anyway, take them out, and
        // count them when the closing line is missing.
        let inline = /\x20?\[(\d+(?:, ?\d+)*)\]/
        if cited.isEmpty {
            cited = text.matches(of: inline).flatMap { $0.1.matches(of: /\d+/).compactMap { Int($0.output) } }
        }
        text = text.replacing(inline, with: "")

        var seen = Set<Int>()
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), cited.filter { seen.insert($0).inserted })
    }

    /// The reply as one line of plain text, for previews.
    static func plainText(_ text: String) -> String {
        let line = blocks(text).map { block in
            switch block {
            case .paragraph(let text), .item(_, let text): text
            }
        }.joined(separator: " ")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let styled = try? AttributedString(markdown: line, options: options) else { return line }
        return String(styled.characters)
    }

    enum Block: Equatable {
        case paragraph(String)
        case item(marker: String, text: String)
    }

    /// The reply as paragraphs and list items. Bold and italics are left in the text for
    /// `AttributedString(markdown:)` to render.
    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func endParagraph() {
            guard !paragraph.isEmpty else { return }
            blocks.append(.paragraph(paragraph.joined(separator: "\n")))
            paragraph = []
        }

        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                endParagraph()
            } else if let match = line.wholeMatch(of: /[-*•]\s+(.+)/) {
                endParagraph()
                blocks.append(.item(marker: "•", text: String(match.1)))
            } else if let match = line.wholeMatch(of: /(\d+)[.)]\s+(.+)/) {
                endParagraph()
                blocks.append(.item(marker: "\(match.1).", text: String(match.2)))
            } else if let match = line.wholeMatch(of: /#{1,6}\s+(.+)/) {
                endParagraph()
                blocks.append(.paragraph(match.1.contains("**") ? String(match.1) : "**\(match.1)**"))
            } else {
                paragraph.append(line)
            }
        }
        endParagraph()
        return blocks
    }
}
