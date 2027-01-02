import SwiftUI
import XCTest
@testable import BabeGetThis

/// Rewriting a field while someone types into it loses letters, so the code is tidied in the pauses.
@MainActor
final class JoinCodeTypingTests: XCTestCase {
    private var app: AppHost!
    private let clock = ManualClock()
    private let model = JoinListViewModel()

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    private var field: UITextField? { Self.field(in: app.window) }

    private static func field(in view: UIView) -> UITextField? {
        view as? UITextField ?? view.subviews.lazy.compactMap(field).first
    }

    private func type(_ text: String) async {
        for character in text {
            field?.insertText(String(character))
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    private func host() async throws {
        app = try await AppHost(hosting: JoinListDialog(model: model, error: nil, isJoining: false,
                                                       onDismiss: {}, onJoin: { _ in }, clock: clock))
        await app.waitUntil("never saw the field") { field?.isFirstResponder == true }
    }

    func testSmallLettersStayUntouchedWhileTypingAndThenBecomeCapitals() async throws {
        try await host()

        await type("abc234")
        XCTAssertEqual(field?.text, "abc234", "rewritten between two letters")
        XCTAssertEqual(model.code, "ABC234", "Join already has the code")

        await app.waitUntil("nothing waits to tidy the field") { clock.sleeperCount == 1 }
        clock.advance(by: .seconds(1))
        await app.waitUntil("still \(field?.text ?? "")") { field?.text == "ABC234" }
    }

    func testASeventhCharacterNeverStays() async throws {
        try await host()

        await type("abc2345")

        await app.waitUntil("still \(field?.text ?? "")") { field?.text == "ABC234" }
    }
}
