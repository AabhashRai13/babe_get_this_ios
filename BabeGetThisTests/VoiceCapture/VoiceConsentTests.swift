import SwiftUI
import XCTest
@testable import BabeGetThis

/// App Review guideline 5.1.2(i): no recording before the user has read who gets it, and agreed.
@MainActor
final class VoiceConsentTests: XCTestCase {
    private var app: AppHost!
    private let recorder = FakeVoiceRecorder()
    private let consent = FakeVoiceConsent(isGiven: false)
    private let permission = FakeMicrophonePermission(granted: true)
    private var switchedToType = 0

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    private func makeModel() -> VoiceCaptureSheetModel {
        VoiceCaptureSheetModel(
            viewModel: VoiceCaptureViewModel(recorder: recorder, transcriber: FakeVoiceTranscriber(),
                                             consent: consent, analytics: NoopVoiceCaptureAnalytics()),
            permission: permission, onDismiss: {}, onSwitchToType: { [unowned self] in switchedToType += 1 })
    }

    private let persist: VoiceCaptureViewModel.Persist = { _ in .success("list-1") }

    func testTheSheetAsksInsteadOfRecording() async {
        let model = makeModel()

        await model.onAppear(persist: persist)
        await settle()

        XCTAssertEqual(model.content, .needsConsent)
        XCTAssertEqual(recorder.startCalls, 0)
    }

    func testTheMicrophoneIsNotAskedForBeforeTheUserAgrees() async {
        permission.status = .undetermined
        let model = makeModel()

        await model.onAppear(persist: persist)
        XCTAssertEqual(permission.requestCalls, 0)

        await model.agreeTapped()
        XCTAssertEqual(permission.requestCalls, 1)
    }

    func testAgreeingIsSavedAndStartsRecording() async {
        let model = makeModel()
        await model.onAppear(persist: persist)

        await model.agreeTapped()
        await voiceTestEventually { model.viewModel.state == .recording }

        XCTAssertTrue(consent.isGiven)
        XCTAssertEqual(recorder.startCalls, 1)

        let nextTime = makeModel()
        await nextTime.onAppear(persist: persist)
        await voiceTestEventually { nextTime.viewModel.state == .recording }
        XCTAssertEqual(recorder.startCalls, 2, "asked only once")
    }

    func testTypingInsteadAgreesToNothing() async {
        let model = makeModel()
        await model.onAppear(persist: persist)

        model.typeInsteadTapped()

        XCTAssertEqual(switchedToType, 1)
        XCTAssertFalse(consent.isGiven)
        XCTAssertEqual(recorder.startCalls, 0)
    }

    func testNoOtherWayIntoRecordingSkipsTheQuestion() async {
        let model = makeModel()
        await model.onAppear(persist: persist)

        model.retryTapped()
        model.sceneBecameActive()
        await model.viewModel.startRecording().value
        await settle()

        XCTAssertEqual(model.content, .needsConsent)
        XCTAssertEqual(recorder.startCalls, 0)
    }

    func testTheSheetNamesBothCompaniesAndLinksThePolicy() async throws {
        var opened: [URL] = []
        let viewModel = VoiceCaptureViewModel(recorder: recorder, transcriber: FakeVoiceTranscriber(),
                                              consent: consent, analytics: NoopVoiceCaptureAnalytics())
        app = try await AppHost(hosting: VoiceCaptureSheet(
            viewModel: viewModel, permission: permission, persist: persist, onDismiss: {}, onSwitchToType: {})
            .environment(\.openURL, OpenURLAction { opened.append($0); return .handled }))

        await app.waitFor(String(localized: .voiceConsentAgree))
        XCTAssertTrue(app.labels.contains { $0.contains("Groq") }, "\(app.labels)")
        XCTAssertTrue(app.labels.contains { $0.contains("Anthropic") }, "\(app.labels)")
        try await app.tap(String(localized: .settingsPrivacyPolicyTitle))
        XCTAssertEqual(opened, [PrivacyPolicy.url])

        try await app.tap(String(localized: .voiceConsentAgree))
        await app.waitUntil("never recorded") { recorder.startCalls == 1 }
    }

    func testBothVoiceEntryPointsUseTheAccountsAgreement() async throws {
        let container = AppContainer(config: .preview, authState: authStateFor("voice-\(UUID().uuidString)"),
                                     database: try AppDatabase.inMemory(), ownership: FakeListOwnershipStore())
        let viewModel = container.makeVoiceCaptureViewModel()

        await viewModel.startRecording().value

        XCTAssertEqual(viewModel.state, .needsConsent)
    }

    func testTheMicrophonePromptSaysWhereRecordingsGo() throws {
        let text = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") as? String)
        XCTAssertTrue(text.contains("Groq") && text.contains("Anthropic"), text)
    }

    private func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }
}
