import ActivityKit
import Foundation
import Observation
import OSLog
import SwiftData

/// The app and its Live Activity share one recorder and one save path, even while the UI is suspended.
@Observable
final class RecordingSession {
    private static var current: RecordingSession?
    let id = UUID().uuidString
    let recorder = Recorder()
    private(set) var finished = false
    private(set) var saveError: String?
    private var context: ModelContext?
    private var pendingEntry: Entry?
    private var processOnSave = false
    @ObservationIgnored private var meterUpdates: Task<Void, Never>?

    static func handle(_ action: RecordingAction, sessionID: String) async throws {
        guard let current, current.id == sessionID else { return }
        await current.perform(action)
        if let message = current.saveError { throw AppError(message: message) }
    }

    /// Clear a previous process's indicator if iOS terminated the recorder.
    static func clearOrphanedActivities() {
        for activity in Activity<RecordingAttributes>.activities where activity.attributes.sessionID != current?.id {
            let id = activity.attributes.sessionID
            Task { await publish(nil, for: id) }
        }
    }

    func start(in context: ModelContext) async throws {
        guard !finished, self.context == nil else { return }
        self.context = context
        processOnSave = Pipeline.processingEnabled
        try await recorder.start { [weak self] in await self?.perform(.pause) }
        Self.current = self
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            let initial = activityState
            _ = try Activity.request(
                attributes: RecordingAttributes(sessionID: id),
                content: ActivityContent(state: initial, staleDate: nil)
            )
            startMeter(from: initial)
        } catch {
            // Live Activities are optional. Keep recording if the system declines the request.
            Logger(subsystem: "com.theoluo.journal", category: "recording").error("Live Activity unavailable: \(error.localizedDescription, privacy: .private)")
        }
    }

    private var activityState: RecordingAttributes.ContentState {
        .init(elapsed: recorder.elapsed, paused: recorder.state == .paused)
    }

    private func startMeter(from initial: RecordingAttributes.ContentState) {
        guard initial.pausedAt == nil else { return }
        meterUpdates = Task { [id, recorder] in
            await Self.streamMeter(for: id, recorder: recorder, initial: initial)
        }
    }

    // Keep the original timer anchor. Publish only changed levels and never queue up old readings.
    @concurrent private static func streamMeter(
        for id: String, recorder: Recorder, initial: RecordingAttributes.ContentState
    ) async {
        guard let activity = Activity<RecordingAttributes>.activities.first(where: {
            $0.attributes.sessionID == id
        }) else { return }
        var state = initial
        while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard activity.activityState == .active else { return }
            let levels = await recorder.recentLevels(RecordingAttributes.Meter.barCount)
            let meter = RecordingAttributes.Meter(levels: levels)
            guard meter != state.meter else { continue }
            state.meter = meter
            let timestamp = Date.now
            guard !Task.isCancelled else { return }
            await activity.update(ActivityContent(state: state, staleDate: nil), timestamp: timestamp)
        }
    }

    // ActivityKit handles stay on their own executor. Only immutable snapshots cross actors.
    @concurrent private static func publish(_ state: RecordingAttributes.ContentState?, for id: String) async {
        guard let activity = Activity<RecordingAttributes>.activities.first(where: {
            $0.attributes.sessionID == id
        }) else { return }
        if let state {
            await activity.update(ActivityContent(state: state, staleDate: nil))
        } else {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    func perform(_ action: RecordingAction) async {
        guard Self.current === self else { return }
        switch action {
        case .pause:
            guard recorder.state == .recording else { return }
            meterUpdates?.cancel()
            recorder.pause()
        case .resume:
            guard recorder.state == .paused else { return }
            recorder.resume()
        case .stop:
            guard let recording = recorder.stop(), let context else { return }
            // Save is never an implicit discard, even for a very short clip.
            let entry = recording.journalEntry(process: processOnSave && Pipeline.processingEnabled)
            context.insert(entry)
            pendingEntry = entry
            save()
            await endActivity()
            return
        }
        let state = activityState
        startMeter(from: state)
        await Self.publish(state, for: id)
    }

    func save() {
        guard let entry = pendingEntry, let context else { return }
        do {
            try context.save()
            pendingEntry = nil
            saveError = nil
            finished = true
            if entry.isProcessing { Pipeline.start(entry, in: context) }
        } catch {
            saveError = error.localizedDescription
        }
    }

    func discard() async {
        guard Self.current === self else { return }
        recorder.discard()
        finished = true
        await endActivity()
    }

    private func endActivity() async {
        meterUpdates?.cancel()
        Self.current = nil
        await Self.publish(nil, for: id)
    }
}

extension Recording {
    func journalEntry(process: Bool) -> Entry {
        let entry = Entry(fileName: fileName, duration: duration, waveform: waveform)
        // Clips shorter than a second can still be played and shared.
        entry.status = process && duration >= 1 ? .transcribing : .local
        return entry
    }
}
