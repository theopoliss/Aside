import Foundation
import Testing
@testable import Aside

@Test func `recording timer freezes while paused and excludes time spent paused`() throws {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    typealias State = RecordingAttributes.ContentState
    let active = State(elapsed: 0, paused: false, now: start)
    #expect(active.pausedAt == nil)
    let paused = State(elapsed: 63.5, paused: true, now: start.addingTimeInterval(63.5))
    let pauseTime = try #require(paused.pausedAt)
    #expect(pauseTime.timeIntervalSince(paused.start) == 63.5)
    let later = pauseTime.addingTimeInterval(120)
    let resumed = State(elapsed: 63.5, paused: false, now: later)
    #expect(resumed.pausedAt == nil)
    #expect(later.addingTimeInterval(1).timeIntervalSince(resumed.start) == 64.5)
}

@Test func `the app embeds its Live Activity extension`() throws {
    #expect(Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool == true)
    let plugins = try #require(Bundle.main.builtInPlugInsURL)
    let widget = try #require(Bundle(url: plugins.appending(path: "AsideWidget.appex")))
    let config = widget.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
    #expect(config?["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension")
}

@Test func `island bars follow recent mic levels and settle in quiet`() {
    typealias Meter = RecordingAttributes.Meter
    #expect(Meter(levels: [0, 0.02, 0.04]).bars == [0, 0, 0, 0, 0])
    #expect(Meter(levels: [0.42, 1]).bars == [0, 0, 0, 7, 14])
    #expect(Meter(levels: [1, 0, 0.42, 0.78, 0.42, 0]).bars == [0, 7, 14, 7, 0])
    #expect(Meter(levels: [1, 0, 0, 0, 0, 0]) == Meter())
}

@Test func `level changes preserve the activity timer and resume starts quiet`() throws {
    typealias State = RecordingAttributes.ContentState
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var state = State(elapsed: 3, paused: false, now: start)
    state.meter = .init(levels: [0.4, 0.7])
    let snapshot = try JSONDecoder().decode(State.self, from: JSONEncoder().encode(state))
    #expect(snapshot.start == start.addingTimeInterval(-3))
    #expect(snapshot.meter == state.meter)
    #expect(State(elapsed: 4, paused: true).meter == .init())
    #expect(State(elapsed: 4, paused: false).meter == .init())
}
