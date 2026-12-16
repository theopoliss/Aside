import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import Aside

/// Importing recordings made elsewhere.
extension PipelineTests {
    /// A scratch folder that is removed when the test ends.
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "import-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func allEntries() throws -> [Entry] {
        try context.fetch(FetchDescriptor<Entry>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    @Test func `a voice memo is copied in, measured, and dated from inside the file`() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let memo = folder.appending(path: "New Recording 7.m4a")
        try makeRecording(at: memo, seconds: 4)
        // The file itself says it was made just now. That outranks the file system's dates,
        // which change when a file is copied or saved somewhere else.
        let longAgo = Date(timeIntervalSince1970: 1_740_000_000)
        try FileManager.default.setAttributes([.creationDate: longAgo, .modificationDate: longAgo], ofItemAtPath: memo.path)

        var steps: [Int] = []
        let outcome = await Importer.importFiles(at: [memo], in: context, startProcessing: false) { done, _ in steps.append(done) }

        #expect(outcome == Importer.Outcome(recordings: 1))
        #expect(steps == [0, 1])
        let entry = try #require(try allEntries().first)
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        #expect(entry.audioURL != memo, "the journal keeps its own copy")
        #expect(FileManager.default.fileExists(atPath: entry.audioURL.path))
        #expect(FileManager.default.fileExists(atPath: memo.path), "the original is left where it was")
        #expect(abs(entry.duration - 4) < 0.2)
        #expect(entry.waveform.count == 110)
        #expect(entry.title.isEmpty, "the model names it, as it does a new recording")
        #expect(entry.status == .local)
        #expect(!entry.isProcessing)
        #expect(abs(entry.createdAt.timeIntervalSinceNow) < 120)
    }

    @Test func `audio that is not AAC is converted so the rest of the app can use it`() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // Named the way the Voice Memos library on a Mac names its files.
        let wave = folder.appending(path: "20250301 104500-1A2B3C4D.wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1))
        do {
            let file = try AVAudioFile(forWriting: wave, settings: format.settings)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 22_050 * 3))
            buffer.frameLength = buffer.frameCapacity
            let samples = try #require(buffer.floatChannelData?[0])
            for index in 0..<Int(buffer.frameLength) {
                samples[index] = 0.4 * sin(Float(index) * 2 * .pi * 220 / 22_050)
            }
            try file.write(from: buffer)
        }

        let outcome = await Importer.importFiles(at: [wave], in: context, startProcessing: false)

        #expect(outcome == Importer.Outcome(recordings: 1))
        let entry = try #require(try allEntries().first)
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        #expect(entry.audioFileName.hasSuffix(".m4a"))
        let stored = try AVAudioFile(forReading: entry.audioURL)
        #expect((stored.fileFormat.settings[AVFormatIDKey] as? NSNumber)?.uint32Value == kAudioFormatMPEG4AAC)
        #expect(abs(entry.duration - 3) < 0.2)
        #expect((try? AVAudioPlayer(contentsOf: entry.audioURL)) != nil)
        #expect(Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: entry.createdAt)
            == DateComponents(year: 2025, month: 3, day: 1, hour: 10, minute: 45))
    }

    @Test func `a folder is searched, what is already there is skipped, and the rest is reported`() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "export/deeper"), withIntermediateDirectories: true)
        try makeRecording(at: folder.appending(path: "export/20250301 104500-1A2B3C4D.m4a"), seconds: 2)
        try makeRecording(at: folder.appending(path: "export/deeper/20250302 081500-5E6F7A8B.m4a"), seconds: 3)
        try write("not a recording", to: folder.appending(path: "export/Notes.txt"))
        try write("not really audio", to: folder.appending(path: "export/Broken.m4a"))
        let pdf = folder.appending(path: "Scan.pdf")
        try write("%PDF", to: pdf)

        let first = await Importer.importFiles(at: [folder.appending(path: "export"), pdf], in: context, startProcessing: false)
        let entries = try allEntries()
        defer { entries.forEach { try? FileManager.default.removeItem(at: $0.audioURL) } }
        // Things in a folder that are not audio are passed over; a file picked by name is reported.
        #expect(first == Importer.Outcome(recordings: 2, failed: ["Broken.m4a", "Scan.pdf"]))
        #expect(entries.map { $0.duration.rounded() } == [2, 3])

        let again = await Importer.importFiles(at: [folder.appending(path: "export")], in: context, startProcessing: false)
        #expect(again == Importer.Outcome(duplicates: 2, failed: ["Broken.m4a"]))
        #expect(try allEntries().count == 2)
    }

    @Test func `recordings with matching dates and durations but different audio are both kept`() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let speech = folder.appending(path: "20250301 104500-A.m4a")
        let silence = folder.appending(path: "20250301 104500-B.m4a")
        try makeRecording(at: speech, seconds: 2)
        try makeRecording(at: silence, seconds: 2, tone: 0)
        let result = await Importer.importFiles(at: [speech, silence], in: context, startProcessing: false)
        let entries = try allEntries()
        defer { entries.forEach { try? FileManager.default.removeItem(at: $0.audioURL) } }
        #expect(result == Importer.Outcome(recordings: 2))
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.status == .local })
    }

    @Test func `a failed import save removes just the uncommitted copy`() throws {
        let other = try makeEntry()
        defer { try? FileManager.default.removeItem(at: other.audioURL) }
        let name = "copy-\(UUID().uuidString).m4a"
        let copy = Recordings.url(for: name)
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: other.audioURL, to: copy)
        let recording = Importer.ImportedRecording(fileName: name, duration: other.duration, waveform: [], createdAt: .now)
        do {
            _ = try recording.persist(in: context, process: false) { _ in throw CocoaError(.fileWriteOutOfSpace) }
            Issue.record("An unsuccessful save must not report success.")
        } catch let error as CocoaError {
            #expect(error.code == .fileWriteOutOfSpace)
        }
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        #expect(FileManager.default.fileExists(atPath: other.audioURL.path))
        try context.save()
        #expect(try allEntries().map(\.id) == [other.id])
        #expect(Importer.Outcome(notSaved: [name]).summary.contains("Could not save"))
    }

    @Test func `the result of an import is put into words`() {
        #expect(Importer.Outcome(recordings: 3).summary == "Imported 3 recordings.")
        #expect(Importer.Outcome(recordings: 1, duplicates: 1).summary == "Imported 1 recording. 1 was already in your journal and was skipped.")
        #expect(Importer.Outcome(duplicates: 4, failed: ["a.pdf", "b.zip", "c.png", "d.mov"]).summary
            == "4 were already in your journal and were skipped. Could not read a.pdf, b.zip, c.png and 1 more.")
        #expect(Importer.Outcome().summary == "No recordings were found.")
    }
}
