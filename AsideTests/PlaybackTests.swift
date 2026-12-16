import Foundation
import MediaPlayer
import SwiftData
import Testing
@testable import Aside

@Test func `the installed app supports background audio`() {
    let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
    #expect(modes?.contains("audio") == true)
}

extension PipelineTests {
    @Test func `a remote play request cannot interrupt recording or lose the paused position`() throws {
        let entry = Entry(fileName: "test-\(UUID().uuidString).m4a", duration: 5, waveform: [])
        try makeRecording(at: entry.audioURL, seconds: 5, tone: 0)
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        context.insert(entry)
        let player = Player()
        defer { player.stop() }

        let center = MPNowPlayingInfoCenter.default()
        player.play(entry, from: 2)
        try #require(player.isPlaying)
        #expect(center.nowPlayingInfo != nil)
        player.setRecordingPresented(true)
        #expect(center.nowPlayingInfo == nil)
        let position = player.currentTime
        #expect(position >= 1.9)
        player.toggle()
        #expect(!player.isPlaying)
        player.setRecordingPresented(false)
        #expect(!player.isPlaying)
        #expect(player.currentTime == position)
        player.setRate(1.25)
        #expect(center.nowPlayingInfo == nil)
        player.play()
        #expect(player.isPlaying)
        #expect(center.nowPlayingInfo != nil)
        player.stop()
        #expect(center.nowPlayingInfo == nil)
    }

    @Test func `only a played recording can appear in the mini player`() throws {
        let entry = Entry(fileName: "test-\(UUID().uuidString).m4a", duration: 5, waveform: [])
        try makeRecording(at: entry.audioURL, seconds: 5, tone: 0)
        defer { try? FileManager.default.removeItem(at: entry.audioURL) }
        context.insert(entry)
        let player = Player()
        defer { player.stop() }

        try #require(player.load(entry))
        player.seek(to: 1)
        #expect(player.miniPlayerEntry == nil)
        player.visibleDetailID = entry.id
        player.play()
        try #require(player.isPlaying)
        #expect(player.miniPlayerEntry == nil)
        player.visibleDetailID = nil
        #expect(player.miniPlayerEntry?.id == entry.id)
        player.pause()
        #expect(player.miniPlayerEntry?.id == entry.id)
        player.stop()
        #expect(player.miniPlayerEntry == nil)
        try #require(player.load(entry))
        #expect(player.miniPlayerEntry == nil)
    }
}

@Test func `the live waveform interpolates within one meter interval`() {
    let interval = AudioAnalysis.frame
    #expect(LiveWaveform.phase(after: -interval) == 0)
    #expect(LiveWaveform.phase(after: 0) == 0)
    #expect(LiveWaveform.phase(after: interval / 2) == 0.5)
    #expect(LiveWaveform.phase(after: interval) == 1)
    #expect(LiveWaveform.phase(after: interval * 2) == 1)
}

@Test func `quiet rooms and isolated clicks leave a flat recording line`() {
    let quiet = [Float](repeating: AudioAnalysis.normalise(db: -42), count: VoiceEnvelope.history)
    #expect(VoiceEnvelope(levels: []).isSilent)
    #expect(VoiceEnvelope(levels: quiet).isSilent)
    for index in quiet.indices {
        var click = quiet
        click[index] = 1
        #expect(VoiceEnvelope(levels: click).isSilent)
    }
}

@Test func `ribbon height eases continuously into and out of sustained speech`() {
    let n = VoiceEnvelope.history
    let speech = Array(repeating: AudioAnalysis.normalise(db: -26), count: n)
    let silence = [Float](repeating: 0, count: n)
    let levels = speech + silence
    let envelopes = (0...levels.count).map { VoiceEnvelope(levels: Array(levels.prefix($0).suffix(n))) }
    let heights = envelopes.map { $0.amplitude(at: 1) }
    #expect(heights[n] > 0.5 && heights[n] < 0.8)
    #expect(Array(heights.prefix(n + 1)) == heights.prefix(n + 1).sorted())
    #expect(Array(heights.suffix(n)) == heights.suffix(n).sorted(by: >))
    #expect(envelopes.last?.isSilent == true)
    for (a, b) in zip(envelopes, envelopes.dropFirst()) {
        for x in [0.0, 0.27, 0.5, 0.82, 1.0] {
            #expect(abs(a.amplitude(at: 1, x: x) - b.amplitude(at: 0, x: x)) < 1e-8)
            let incoming = a.amplitude(at: 1, x: x) - a.amplitude(at: 0.999, x: x)
            let outgoing = b.amplitude(at: 0.001, x: x) - b.amplitude(at: 0, x: x)
            #expect(abs(incoming - outgoing) < 1e-6)
        }
    }
}

@Test func `a syllable reaches the right edge first and fades out on the left`() {
    let n = VoiceEnvelope.history
    let burst = [Float](repeating: AudioAnalysis.normalise(db: -24), count: 4)
    let first = VoiceEnvelope(levels: burst)
    let last = VoiceEnvelope(levels: burst + Array(repeating: 0, count: 6))
    let peak = first.amplitude(at: 1)
    #expect(peak > 0.4)
    #expect(first.amplitude(at: 1, x: 0) == 0)
    #expect(last.amplitude(at: 1, x: 0) == peak)
    #expect(last.amplitude(at: 1) < peak / 10)
    #expect(VoiceEnvelope(levels: Array(repeating: 0, count: n)).isSilent)
}
