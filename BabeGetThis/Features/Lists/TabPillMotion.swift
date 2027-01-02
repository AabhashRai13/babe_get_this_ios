import SwiftUI

/// How the lists screen moves when the tab changes: the pill and the tab content slide, and the
/// new tab's symbol bounces. Under Reduce Motion they only cross-fade.
struct TabPillMotion: Equatable {
    let reduceMotion: Bool

    var slidesPill: Bool { !reduceMotion }

    var slidesPanes: Bool { !reduceMotion }

    var animation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.3, dampingFraction: 0.8)
    }

    /// The tab whose symbol bounces: the one just selected, when motion is allowed.
    func tabToBounce(from old: ListsViewModel.Tab, to new: ListsViewModel.Tab) -> ListsViewModel.Tab? {
        reduceMotion || old == new ? nil : new
    }
}
