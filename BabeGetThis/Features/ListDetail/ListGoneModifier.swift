import SwiftUI

/// Closes whatever is open over a deleted list, says that it is gone, then leaves the screen.
private struct ListGoneModifier: ViewModifier {
    /// Longer than a sheet or an alert takes to go away: iOS can drop an alert presented meanwhile.
    private static let closingTime = Duration.milliseconds(700)

    let listId: String
    let repository: ShoppingListRepository
    let chrome: ListDetailChromeModel
    let leaveGuard: ListLeaveGuard
    @State private var watch = OpenListWatch()
    @State private var isAlertPresented = false
    @Environment(\.dismiss) private var dismiss

    private var canSayGone: Bool { watch.isGone && !chrome.isCoveringTheList && !leaveGuard.isConfirming }

    func body(content: Content) -> some View {
        content
            .task { await watch.follow(repository.listById(listId)) }
            .onChange(of: watch.isGone) { _, isGone in
                guard isGone else { return }
                leaveGuard.stay()
                chrome.closeEverything()
            }
            .task(id: canSayGone) {
                guard canSayGone, (try? await Task.sleep(for: Self.closingTime)) != nil else { return }
                isAlertPresented = true
            }
            .alert(Text(.errorListGone), isPresented: $isAlertPresented) {
                Button(.ok) { dismiss() }
            }
    }
}

extension View {
    func leavesWhenListIsGone(listId: String, repository: ShoppingListRepository,
                              chrome: ListDetailChromeModel, leaveGuard: ListLeaveGuard) -> some View {
        modifier(ListGoneModifier(listId: listId, repository: repository, chrome: chrome, leaveGuard: leaveGuard))
    }
}
