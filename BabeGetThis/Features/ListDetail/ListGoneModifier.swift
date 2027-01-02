import SwiftUI

/// Closes whatever is open over a deleted list, says that it is gone, then leaves the screen.
private struct ListGoneModifier: ViewModifier {
    let listId: String
    let repository: ShoppingListRepository
    let chrome: ListDetailChromeModel
    let leaveGuard: ListLeaveGuard
    @State private var watch = OpenListWatch()
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .task { await watch.follow(repository.listById(listId)) }
            .onChange(of: watch.isGone) { _, isGone in
                guard isGone else { return }
                leaveGuard.stay()
                chrome.closeEverything()
            }
            .alert(Text(.errorListGone), isPresented: Binding(
                get: { watch.isGone && !chrome.isCoveringTheList }, set: { _ in }
            )) {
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
