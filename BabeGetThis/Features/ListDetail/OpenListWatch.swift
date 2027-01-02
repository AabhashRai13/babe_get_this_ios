import Foundation
import Observation

/// Notices when the list on screen is deleted by someone else: a partner, or the account's other phone.
/// Their Undo brings it back.
@MainActor
@Observable
final class OpenListWatch {
    private(set) var isGone = false

    func follow(_ lists: AsyncThrowingStream<ShoppingList?, any Error>) async {
        var hasBeenThere = false
        do {
            for try await list in lists {
                if list != nil { hasBeenThere = true }
                isGone = hasBeenThere && list == nil
            }
        } catch {
            // Unreadable is not deleted: the screen stays, and the items' own read reports the failure.
        }
    }
}
