import Foundation

/// One item's tick between the first tap and the store catching up.
struct TickMoment: Equatable {
    static let settleDelay: Duration = .milliseconds(350)
    static let confirmationGrace: Duration = .milliseconds(500)

    /// The stored value when the first tap landed.
    let origin: Bool
    /// What the row looks like now.
    private(set) var shown: Bool

    init(stored: Bool) {
        origin = stored
        shown = !stored
    }

    mutating func tapAgain() {
        shown.toggle()
    }

    var isBackAtOrigin: Bool { shown == origin }

    /// Back at the origin, a stale stored value looks the same as a confirming one, so it never confirms.
    func isConfirmed(byStored stored: Bool) -> Bool {
        !isBackAtOrigin && stored == shown
    }
}
