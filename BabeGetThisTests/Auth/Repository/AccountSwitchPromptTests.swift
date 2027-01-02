import XCTest
@testable import BabeGetThis

@MainActor
final class AccountSwitchPromptTests: XCTestCase {
    private func makePrompt(unsynced: Bool, sheetIsUp: Bool = true) -> AccountSwitchPrompt {
        let prompt = AccountSwitchPrompt(hasUnsyncedChanges: { _ in unsynced })
        if sheetIsUp { prompt.signInSheetAppeared() }
        return prompt
    }

    private func ask(_ prompt: AccountSwitchPrompt) async -> Task<Bool, Never> {
        let asking = Task { await prompt.mayReplaceLists(of: "user-1") }
        await voiceTestEventually { prompt.isPresented }
        XCTAssertTrue(prompt.isPresented)
        return asking
    }

    func testNothingUnsavedNeedsNoQuestion() async {
        let prompt = makePrompt(unsynced: false)

        let mayReplace = await prompt.mayReplaceLists(of: "user-1")

        XCTAssertTrue(mayReplace)
        XCTAssertFalse(prompt.isPresented)
    }

    func testUnsavedChangesWaitForTheAnswer() async {
        for answer in [true, false] {
            let prompt = makePrompt(unsynced: true)
            let asking = await ask(prompt)

            prompt.answer(mayReplace: answer)

            let mayReplace = await asking.value
            XCTAssertEqual(mayReplace, answer)
            XCTAssertFalse(prompt.isPresented)
        }
    }

    func testClosingTheSignInSheetKeepsTheLists() async {
        let prompt = makePrompt(unsynced: true)
        let asking = await ask(prompt)

        prompt.signInSheetClosed()

        let mayReplace = await asking.value
        XCTAssertFalse(mayReplace)
        XCTAssertFalse(prompt.isPresented)
    }

    func testWithNoSheetToAskOnTheListsStay() async {
        let prompt = makePrompt(unsynced: true, sheetIsUp: false)

        let mayReplace = await prompt.mayReplaceLists(of: "user-1")

        XCTAssertFalse(mayReplace)
        XCTAssertFalse(prompt.isPresented)
    }
}
