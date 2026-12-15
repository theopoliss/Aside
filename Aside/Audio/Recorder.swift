import AVFoundation
import Observation

/// What a finished recording hands to the journal.
struct Recording {
    let fileName: String
    let duration: Double
    let waveform: [Float]
}

/// Records one entry to an AAC file, with pause/resume and a live level track.
@Observable
final class Recorder {
    enum State { case idle, recording, paused }

    private(set) var state: State = .idle
    private(set) var elapsed: Double = 0
    /// One loudness sample (0...1) every 50 ms since recording began.
    private(set) var levels: [Float] = []
    private(set) var permissionDenied = false

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var fileName = ""
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var interruptions: Task<Void, Never>?

    func start() async throws {
        guard state == .idle else { return }
        guard await AVAudioApplication.requestRecordPermission() else {
            permissionDenied = true
            throw AppError(message: "Microphone access is off. Turn it on in Settings to record.")
        }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)
        try FileManager.default.createDirectory(at: Recordings.directory, withIntermediateDirectories: true)

        fileName = "\(UUID().uuidString).m4a"
        let recorder = try AVAudioRecorder(url: Recordings.url(for: fileName), settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 64_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ])
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            throw AppError(message: "The recording could not be started.")
        }
        self.recorder = recorder
        state = .recording

        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                self?.sample()
            }
        }
        // A phone call or Siri pauses the recorder underneath us; reflect that in the UI.
        interruptions = Task { [weak self] in
            let began = NotificationCenter.default
                .notifications(named: AVAudioSession.interruptionNotification)
                .compactMap { $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt }
                .filter { $0 == AVAudioSession.InterruptionType.began.rawValue }
            for await _ in began { self?.pause() }
        }
    }

    func pause() {
        guard state == .recording else { return }
        recorder?.pause()
        state = .paused
    }

    func resume() {
        guard state == .paused, let recorder else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if recorder.record() { state = .recording }
    }

    /// Finishes the file and returns it, or nil if nothing was being recorded.
    func stop() -> Recording? {
        guard let recorder, state != .idle else { return nil }
        let duration = recorder.currentTime
        recorder.stop()
        let recording = Recording(fileName: fileName, duration: duration, waveform: AudioAnalysis.waveform(from: levels))
        reset()
        return recording
    }

    func discard() {
        guard let recorder else { return }
        recorder.stop()
        recorder.deleteRecording()
        reset()
    }

    private func sample() {
        guard let recorder, state == .recording else { return }
        recorder.updateMeters()
        elapsed = recorder.currentTime
        levels.append(AudioAnalysis.normalise(db: recorder.averagePower(forChannel: 0)))
    }

    private func reset() {
        meter?.cancel()
        interruptions?.cancel()
        recorder = nil
        state = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
