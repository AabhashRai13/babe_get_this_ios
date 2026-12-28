/// Which sheet a screen shows, and which one is waiting for it to finish closing.
struct SheetHandoff<Route: Equatable>: Equatable {
    private(set) var presented: Route?
    private(set) var pending: Route?
    private(set) var isDismissing = false

    var isBusy: Bool { presented != nil || isDismissing }

    func isRequested(_ route: Route) -> Bool {
        presented == route || pending == route
    }

    mutating func present(_ route: Route) {
        guard route != presented else { return }
        if isBusy {
            pending = route
            close()
        } else {
            presented = route
        }
    }

    mutating func dismiss() {
        pending = nil
        close()
    }

    // Keeps `pending`: SwiftUI may also clear the binding for a close the app started for a handoff.
    mutating func swipedAway() {
        close()
    }

    mutating func didDismiss() {
        guard isDismissing else { return }
        isDismissing = false
        presented = pending
        pending = nil
    }

    private mutating func close() {
        guard presented != nil else { return }
        presented = nil
        isDismissing = true
    }
}
