import AVFoundation
import SwiftData
import UniformTypeIdentifiers

/// Brings in recordings made in other apps.
///
/// iOS gives an app no way to read the Voice Memos library, so every recording arrives as a file
/// the user hands over: chosen in the file picker, or sent to the app from a share sheet, which
/// the document type in `Info.plist` makes possible. Each becomes an ordinary entry dated to when
/// it was recorded.
enum Importer {
    nonisolated struct Outcome: Sendable, Equatable {
        var recordings = 0
        /// Files that were already in the journal and were left alone.
        var duplicates = 0
        /// Names of files that could not be read.
        var failed: [String] = []
        /// Copies that could not be committed to the journal.
        var notSaved: [String] = []

        var summary: String {
            var sentences: [String] = []
            if recordings > 0 {
                sentences.append("Imported \(recordings) recording\(recordings == 1 ? "" : "s").")
            }
            if duplicates > 0 {
                sentences.append("\(duplicates == 1 ? "1 was" : "\(duplicates) were") already in your journal and \(duplicates == 1 ? "was" : "were") skipped.")
            }
            if !failed.isEmpty {
                let names = failed.prefix(3).joined(separator: ", ") + (failed.count > 3 ? " and \(failed.count - 3) more" : "")
                sentences.append("Could not read \(names).")
            }
            if !notSaved.isEmpty {
                let names = notSaved.prefix(3).joined(separator: ", ") + (notSaved.count > 3 ? " and \(notSaved.count - 3) more" : "")
                sentences.append("Could not save \(names). Check available storage and try again.")
            }
            return sentences.isEmpty ? "No recordings were found." : sentences.joined(separator: " ")
        }
    }

    /// What the file picker offers: audio, and folders of it.
    static let contentTypes: [UTType] = [.audio, .folder] + [UTType(filenameExtension: "qta")].compactMap { $0 }

    /// Imports files, and everything inside any folders among them. Entries are added as each file
    /// is read, so they show up in the journal straight away; processing starts once all are in,
    /// oldest first.
    static func importFiles(
        at urls: [URL], in context: ModelContext, startProcessing: Bool = true,
        progress: (_ done: Int, _ total: Int) -> Void = { _, _ in }
    ) async -> Outcome {
        // A picked folder's permission covers the files inside it.
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        // An import begun without consent stays local, even if Settings changes mid-import.
        let process = startProcessing && Pipeline.processingEnabled
        let existing = (try? context.fetch(FetchDescriptor<Entry>())) ?? []
        var known = existing.map { (date: $0.createdAt, duration: $0.duration, waveform: $0.waveformData) }

        let files = expand(urls)
        var outcome = Outcome()
        var added: [Entry] = []
        for (index, url) in files.enumerated() {
            progress(index, files.count)
            guard isAudio(url) else {
                outcome.failed.append(url.lastPathComponent)
                continue
            }
            do {
                let recording = try await recording(from: url)
                // Several exports can share a timestamp and duration. Check the audio too.
                let waveform = recording.waveform.packed
                if known.contains(where: {
                    abs($0.date.timeIntervalSince(recording.createdAt)) < 1 &&
                    abs($0.duration - recording.duration) < 0.1 && $0.waveform == waveform
                }) {
                    try? FileManager.default.removeItem(at: Recordings.url(for: recording.fileName))
                    outcome.duplicates += 1
                    continue
                }
                do {
                    let entry = try recording.persist(in: context, process: process && Pipeline.processingEnabled)
                    known.append((recording.createdAt, recording.duration, waveform))
                    if entry.isProcessing { added.append(entry) }
                    outcome.recordings += 1
                    removeInboxCopy(of: url)
                } catch {
                    Log.pipeline.error("Import could not be saved: \(error.localizedDescription, privacy: .private)")
                    outcome.notSaved.append(url.lastPathComponent)
                }
            } catch {
                Log.pipeline.error("Import failed for \(url.lastPathComponent, privacy: .private): \(error.localizedDescription, privacy: .private)")
                outcome.failed.append(url.lastPathComponent)
            }
        }
        progress(files.count, files.count)

        let pending = added.filter { $0.modelContext != nil && !$0.isDeleted }
        for entry in pending.sorted(by: { $0.createdAt < $1.createdAt }) {
            Pipeline.start(entry, in: context, behindOthers: true)
        }
        return outcome
    }

    // MARK: Files

    nonisolated static func isAudio(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        // QuickTime audio, which newer Voice Memos recordings can be.
        if ext == "qta" { return true }
        return UTType(filenameExtension: ext)?.conforms(to: .audio) ?? false
    }

    /// The files to import: those given, and for a folder, the recordings anywhere inside it.
    /// Other things in a folder are passed over without comment.
    private nonisolated static func expand(_ urls: [URL]) -> [URL] {
        var files: [URL] = []
        for url in urls {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                files.append(url)
                continue
            }
            let contents = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
            var inside: [URL] = []
            while let item = contents?.nextObject() as? URL {
                if (try? item.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, isAudio(item) {
                    inside.append(item)
                }
            }
            files += inside.sorted { $0.path < $1.path }
        }
        return files
    }

    /// A file sent from another app's share sheet is copied into `Documents/Inbox` first. Once
    /// imported, that copy has done its job.
    private nonisolated static func removeInboxCopy(of url: URL) {
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory).standardizedFileURL.path
        if url.standardizedFileURL.path.hasPrefix(inbox + "/") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private nonisolated static func fileDate(of url: URL) -> Date {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        // A copy keeps the original's modification date more often than its creation date.
        let earliest = [values?.creationDate, values?.contentModificationDate].compactMap { $0 }.min()
        return min(earliest ?? .now, .now)
    }

    // MARK: Recordings

    nonisolated struct ImportedRecording: Sendable {
        let fileName: String
        let duration: Double
        let waveform: [Float]
        let createdAt: Date

        /// Commit each entry before counting it or removing its Inbox source. A failed
        /// insert should never roll back unrelated work in the shared model context.
        @MainActor func persist(
            in context: ModelContext, process: Bool, save: (ModelContext) throws -> Void = { try $0.save() }
        ) throws -> Entry {
            let entry = Entry(fileName: fileName, duration: duration, waveform: waveform, createdAt: createdAt)
            entry.status = process ? .transcribing : .local
            context.insert(entry)
            do {
                try save(context)
                return entry
            } catch {
                context.delete(entry)
                try? FileManager.default.removeItem(at: Recordings.url(for: fileName))
                throw error
            }
        }
    }

    /// Copies an audio file into the app's recordings and measures it.
    @concurrent private nonisolated static func recording(from url: URL) async throws -> ImportedRecording {
        let createdAt = await recordedDate(of: url)
        try FileManager.default.createDirectory(at: Recordings.directory, withIntermediateDirectories: true)
        let fileName = "\(UUID().uuidString).m4a"
        let destination = Recordings.url(for: fileName)
        do {
            // The app's own recordings are AAC in an .m4a file, and the rest of the app (playback,
            // cutting into pieces, uploading) is only ever run on those. Anything else is converted.
            if isAAC(url) {
                try FileManager.default.copyItem(at: url, to: destination)
            } else {
                try await AudioAnalysis.convert(url, to: destination)
            }
            let file = try AVAudioFile(forReading: destination)
            let duration = Double(file.length) / file.processingFormat.sampleRate
            guard duration >= 1 else {
                throw AppError(message: "The recording is shorter than a second.")
            }
            let levels = try await AudioAnalysis.levels(of: destination)
            return ImportedRecording(fileName: fileName, duration: duration, waveform: AudioAnalysis.waveform(from: levels), createdAt: createdAt)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    private nonisolated static func isAAC(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "m4a", let file = try? AVAudioFile(forReading: url) else { return false }
        return (file.fileFormat.settings[AVFormatIDKey] as? NSNumber)?.uint32Value == kAudioFormatMPEG4AAC
    }

    /// When the recording was made: from a file name that starts with the date and time, as the
    /// files in the Voice Memos library on a Mac do ("20250301 104500-1A2B3C4D.m4a"); otherwise
    /// from the date written inside the file; failing that, from the file's own dates.
    private nonisolated static func recordedDate(of url: URL) async -> Date {
        if let stamp = url.lastPathComponent.prefixMatch(of: #/(\d{8}) (\d{6})/#) {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyyMMdd HHmmss"
            if let date = format.date(from: "\(stamp.1) \(stamp.2)"), date <= .now {
                return date
            }
        }
        if let item = try? await AVURLAsset(url: url).load(.creationDate),
           let date = try? await item.load(.dateValue),
           date.timeIntervalSince1970 > 0, date <= .now {
            return date
        }
        return fileDate(of: url)
    }
}
