import Foundation
import Observation

/// Orchestrates record -> transcribe -> persist. No review step: once items come back the
/// persist closure creates the list and the host navigates into it.
///
/// Only knows the recorder, the transcriber and a `persist` closure seeded by the sheet,
/// so it stays agnostic about shopping-list storage.
@MainActor
@Observable
final class VoiceCaptureViewModel {
    typealias Persist = @MainActor ([ItemDraft]) async -> Result<String, VoiceError>

    private(set) var state: VoiceCaptureState = .idle

    @ObservationIgnored private let recorder: VoiceRecording
    @ObservationIgnored private let transcriber: VoiceTranscribing
    @ObservationIgnored private let consent: any VoiceSharingConsenting
    @ObservationIgnored private let analytics: VoiceCaptureAnalytics
    /// Asks iOS for time to finish after the app leaves the foreground; returns the call that
    /// gives it back.
    @ObservationIgnored private let beginBackgroundTime: @MainActor (String) -> @MainActor () -> Void
    @ObservationIgnored private let deleteFile: @MainActor (URL) -> Void
    @ObservationIgnored private var persist: Persist?
    /// In-flight start (tone + mic open). Stop waits for it; cancel aborts it.
    @ObservationIgnored private var recordTask: Task<Void, Never>?
    /// In-flight transcribe + persist, so cancel() means nothing lands.
    @ObservationIgnored private var transcribeTask: Task<Void, Never>?
    /// Background time held from stop until that upload and save end, or until cancel().
    @ObservationIgnored private var transcribeBackgroundTime: BackgroundTimeGrant?
    /// Set while a recording is live; tells a real abort from the sheet's post-success reset.
    @ObservationIgnored private var recordingStartedAt: Date?

    init(
        recorder: VoiceRecording,
        transcriber: VoiceTranscribing,
        consent: any VoiceSharingConsenting,
        analytics: VoiceCaptureAnalytics,
        beginBackgroundTime: @escaping @MainActor (String) -> @MainActor () -> Void = SystemBackgroundTime.begin,
        deleteFile: @escaping @MainActor (URL) -> Void = { try? FileManager.default.removeItem(at: $0) }
    ) {
        self.recorder = recorder
        self.transcriber = transcriber
        self.consent = consent
        self.analytics = analytics
        self.beginBackgroundTime = beginBackgroundTime
        self.deleteFile = deleteFile
        recorder.onEndedOnItsOwn = { [weak self] in self?.recordingEndedOnItsOwn() }
    }

    func setPersist(_ block: @escaping Persist) {
        persist = block
    }

    func onSheetOpened() {
        analytics.track(.sheetOpened)
    }

    /// Whether recording may start; asks for the user's agreement when it may not.
    func confirmConsent() -> Bool {
        if consent.isGiven { return true }
        state = .needsConsent
        return false
    }

    func giveConsent() {
        consent.give()
        state = .idle
    }

    func onPermissionResult(granted: Bool) {
        state = granted ? .idle : .needsPermission
    }

    @discardableResult
    func startRecording() -> Task<Void, Never> {
        guard confirmConsent() else { return Task {} }
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                // Recording is announced only once start() returns, i.e. the mic is live.
                try await recorder.start()
                if Task.isCancelled {
                    recorder.cancel()
                    return
                }
                recordingStartedAt = Date()
                state = .recording
                analytics.track(.recordingStarted)
            } catch is CancellationError {
                return
            } catch {
                // cancel() already reset everything; a late failure must not overwrite that.
                if Task.isCancelled { return }
                recorder.cancel()
                recordingStartedAt = nil
                state = .failed(String(localized: .voiceErrorStart))
                analytics.track(.recordingFailed)
            }
        }
        recordTask = task
        return task
    }

    @discardableResult
    func stopRecording() -> Task<Void, Never> {
        // Already stopping (the recorder ended on its own, and a Stop tap landed before the sheet
        // re-rendered): one stop and one upload, and cancel() still reaches that upload.
        if state == .transcribing || state == .saving, let transcribeTask { return transcribeTask }
        // Now, not in the task: the recorder ending on its own in the same moment must already
        // see that the recording is over, or it stops (and uploads) a second time.
        state = .transcribing
        // This stop can be the app leaving the foreground (Home, a call). Ask iOS for time now,
        // before the notification handler returns, or the app is suspended mid-upload and what
        // was said is lost. Held through the save.
        let backgroundTime = BackgroundTimeGrant(end: beginBackgroundTime("Voice upload"))
        transcribeBackgroundTime = backgroundTime
        let task = Task { [weak self] in
            defer { backgroundTime.end() }
            guard let self else { return }
            // Wait for start() (tone + mic open) so we never stop a recorder that doesn't exist yet.
            await recordTask?.value
            if Task.isCancelled { return }
            recordingStartedAt = nil
            do {
                let file = try await recorder.stop()
                defer { deleteFile(file) }
                await transcribeAndPersist(file)
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                recorder.cancel()
                state = .failed(String(localized: .voiceErrorFinish))
            }
        }
        transcribeTask = task
        return task
    }

    /// The mic went off without the user: the 30 s cap, a call or Siri, or the app leaving the
    /// foreground. What was said so far is transcribed as if Stop had been tapped, instead of the
    /// sheet showing "Listening" over a mic that is off.
    private func recordingEndedOnItsOwn() {
        guard state == .recording else { return }
        stopRecording()
    }

    private func transcribeAndPersist(_ file: URL) async {
        let startedAt = Date()
        func latency() -> Int { Int(Date().timeIntervalSince(startedAt) * 1000) }
        do {
            let items = try await transcriber.transcribeAndParse(audioFile: file)
            if Task.isCancelled { return }
            if items.isEmpty {
                state = .failed(String(localized: .voiceErrorNoItems))
                // A failure from the user's side, not a zero-item success.
                analytics.track(.transcriptionFailed(reason: .nothingHeard, latencyMillis: latency()))
                return
            }
            analytics.track(.transcriptionCompleted(latencyMillis: latency(), itemCount: items.count))
            await persistDrafts(items.map { $0.toItemDraft() })
        } catch is CancellationError {
            return
        } catch {
            // Cancellation is cooperative: the upload can still fail (4xx/5xx, decode, no token)
            // after cancel(). Nothing may land after cancel (VOICE-04), not even a failure.
            if Task.isCancelled { return }
            let voiceError = VoiceError.fromThrown(error)
            state = .failed(voiceError.message)
            // The error category only, never its message (it can carry server text).
            analytics.track(.transcriptionFailed(reason: VoiceCaptureFailureReason(voiceError), latencyMillis: latency()))
        }
    }

    private func persistDrafts(_ drafts: [ItemDraft]) async {
        guard let persist else {
            state = .failed(String(localized: .voiceErrorSave))
            return
        }
        state = .saving
        let result = await persist(drafts)
        if Task.isCancelled { return }
        switch result {
        case .success:
            state = .done
            analytics.track(.itemsSaved(itemCount: drafts.count))
        case .failure(let error):
            state = .failed(error.message)
        }
    }

    /// Aborts whatever is in flight and resets. Safe from any state.
    func cancel() {
        if let startedAt = recordingStartedAt {
            analytics.track(.recordingCancelled(elapsedMillis: Int(Date().timeIntervalSince(startedAt) * 1000)))
            recordingStartedAt = nil
        }
        recordTask?.cancel()
        recordTask = nil
        transcribeTask?.cancel()
        transcribeTask = nil
        // Now, not when the cancelled upload unwinds: nothing it does after this can land.
        transcribeBackgroundTime?.end()
        transcribeBackgroundTime = nil
        recorder.cancel()
        state = .idle
    }
}

/// One stretch of background time. `end()` gives it back once, so cancel() and the cancelled
/// upload unwinding later can both call it.
@MainActor
private final class BackgroundTimeGrant {
    private var endTime: (@MainActor () -> Void)?

    init(end: @escaping @MainActor () -> Void) {
        endTime = end
    }

    func end() {
        endTime?()
        endTime = nil
    }
}
