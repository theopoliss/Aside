import ActivityKit
import AppIntents
import Foundation

nonisolated struct RecordingAttributes: ActivityAttributes {
    let sessionID: String

    /// A short, quantized envelope. No audio samples leave the recorder.
    struct Meter: Codable, Hashable {
        static let barCount = 5
        let bars: [UInt8]

        init(levels: [Float] = []) {
            let recent = levels.suffix(Self.barCount)
            // The recorder maps -50...0 dB to 0...1. Give speech more of the available height.
            bars = Array(repeating: 0, count: Self.barCount - recent.count) + recent.map { level in
                let strength = min(1, max(0, (level - 0.06) / 0.72))
                return UInt8((strength * 14).rounded())
            }
        }
    }

    struct ContentState: Codable, Hashable {
        let start: Date
        let pausedAt: Date?
        var meter = Meter()

        // Let the system draw the timer. Rebase it on actual audio time after a pause.
        init(elapsed: TimeInterval, paused: Bool, now: Date = .now) {
            start = now.addingTimeInterval(-elapsed)
            pausedAt = paused ? now : nil
        }
    }
}

nonisolated enum RecordingAction: String, AppEnum {
    case pause, resume, stop

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Recording control"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .pause: "Pause", .resume: "Resume", .stop: "Finish and save"
    ]
}

struct RecordingControlIntent: LiveActivityIntent, AudioRecordingIntent {
    static let title: LocalizedStringResource = "Control Aside recording"
    static let isDiscoverable = false

    @Parameter(title: "Recording") var sessionID: String
    @Parameter(title: "Action") var action: RecordingAction

    init() {}

    init(_ action: RecordingAction, sessionID: String) {
        self.action = action
        self.sessionID = sessionID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // iOS routes Live Activity intents to the app process, which owns the recorder.
        #if !WIDGET_EXTENSION
        try await RecordingSession.handle(action, sessionID: sessionID)
        #endif
        return .result()
    }
}
