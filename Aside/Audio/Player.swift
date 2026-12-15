import AVFoundation
import MediaPlayer
import Observation

/// The app's single audio player. It lives above the navigation stack, so playback continues as
/// the user moves between screens.
@Observable
final class Player {
    private(set) var entry: Entry?
    private(set) var title = ""
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var rate: Float = 1
    /// Index of the transcript segment being spoken, or nil before playback has started.
    private(set) var activeSegment: Int?
    /// The entry whose detail screen is on show; the mini player hides for it.
    var visibleDetailID: UUID?

    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var segmentStarts: [Double] = []
    @ObservationIgnored private var ticker: Task<Void, Never>?

    init() {
        registerRemoteCommands()
    }

    /// Prepares an entry for playback. Returns false when its audio file cannot be opened.
    @discardableResult
    func load(_ entry: Entry) -> Bool {
        if self.entry?.id == entry.id, audio != nil { return true }
        stop()
        guard let audio = try? AVAudioPlayer(contentsOf: entry.audioURL) else { return false }
        audio.enableRate = true
        audio.rate = rate
        audio.prepareToPlay()
        self.audio = audio
        self.entry = entry
        title = entry.displayTitle
        duration = audio.duration
        segmentStarts = entry.segments.map(\.start)
        return true
    }

    func play(_ entry: Entry, from time: Double? = nil) {
        guard load(entry) else { return }
        if let time { seek(to: time) }
        play()
    }

    func play() {
        guard let audio else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        guard audio.play() else { return }
        isPlaying = true
        updateActiveSegment()
        updateNowPlaying()

        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                guard !Task.isCancelled, let self, let audio = self.audio else { return }
                if audio.isPlaying {
                    self.currentTime = audio.currentTime
                    self.updateActiveSegment()
                } else if self.isPlaying {
                    // Reached the end.
                    self.isPlaying = false
                    self.currentTime = 0
                    self.activeSegment = nil
                    self.updateNowPlaying()
                    return
                }
            }
        }
    }

    func pause() {
        guard let audio else { return }
        audio.pause()
        ticker?.cancel()
        isPlaying = false
        currentTime = audio.currentTime
        updateNowPlaying()
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to time: Double) {
        guard let audio else { return }
        let clamped = min(max(0, time), max(0, duration - 0.05))
        audio.currentTime = clamped
        currentTime = clamped
        updateActiveSegment()
        updateNowPlaying()
    }

    func skip(_ seconds: Double) {
        seek(to: currentTime + seconds)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        audio?.rate = newRate
        updateNowPlaying()
    }

    /// Unloads the current entry.
    func stop() {
        ticker?.cancel()
        audio?.stop()
        audio = nil
        entry = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        activeSegment = nil
        segmentStarts = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func updateActiveSegment() {
        let index = (isPlaying || currentTime > 0) ? segmentStarts.lastIndex { $0 <= currentTime + 0.05 } : nil
        if index != activeSegment { activeSegment = index }
    }

    // MARK: Lock screen and headphone controls

    private func updateNowPlaying() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0,
        ]
    }

    /// The system may call these handlers off the main thread, so each one hops back explicitly.
    nonisolated private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(-15) }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(15) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }
}
