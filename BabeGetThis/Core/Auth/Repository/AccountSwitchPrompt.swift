import Foundation
import Observation

/// Asked before a sign-in replaces another account's lists on this phone.
protocol AccountSwitchConfirming: Sendable {
    func mayReplaceLists(of accountId: String) async -> Bool
}

/// Asks on the sign-in sheet, and only when changes would be lost. Without an answer the lists stay.
@MainActor
@Observable
final class AccountSwitchPrompt: AccountSwitchConfirming {
    private(set) var isPresented = false
    @ObservationIgnored private var isSignInSheetUp = false
    @ObservationIgnored private var waiting: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private let hasUnsyncedChanges: @Sendable (String) async -> Bool

    init(hasUnsyncedChanges: @escaping @Sendable (String) async -> Bool) {
        self.hasUnsyncedChanges = hasUnsyncedChanges
    }

    func signInSheetAppeared() { isSignInSheetUp = true }

    func signInSheetClosed() {
        isSignInSheetUp = false
        answer(mayReplace: false)
    }

    func mayReplaceLists(of accountId: String) async -> Bool {
        guard await hasUnsyncedChanges(accountId) else { return true }
        guard isSignInSheetUp, waiting == nil else { return false }
        isPresented = true
        return await withCheckedContinuation { waiting = $0 }
    }

    func answer(mayReplace: Bool) {
        isPresented = false
        waiting?.resume(returning: mayReplace)
        waiting = nil
    }
}
