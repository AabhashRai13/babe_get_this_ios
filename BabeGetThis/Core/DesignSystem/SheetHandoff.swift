import SwiftUI

/// Which sheet a screen shows, and which one is waiting for it to finish closing.
struct SheetHandoff<Route: Equatable>: Equatable {
    private(set) var presented: Route?
    private(set) var pending: Route?
    private(set) var isDismissing = false

    var isBusy: Bool { presented != nil || isDismissing }

    /// The sheet that is up, or the one about to be.
    var requested: Route? { presented ?? pending }

    func isRequested(_ route: Route) -> Bool { requested == route }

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

enum SheetDismissal {
    /// Longer than any sheet takes to slide away.
    static let timeout = Duration.seconds(2)
}

extension View {
    /// Calls `onTimeout` when a dismissal is still in progress after `timeout`. SwiftUI reports
    /// no dismissal for a sheet that was closed before it reached the screen.
    func sheetDismissalWatchdog(
        isDismissing: Bool,
        timeout: Duration = SheetDismissal.timeout,
        clock: any Clock<Duration> = ContinuousClock(),
        onTimeout: @escaping () -> Void
    ) -> some View {
        task(id: isDismissing) {
            guard isDismissing, (try? await clock.sleep(for: timeout)) != nil else { return }
            onTimeout()
        }
    }
}
