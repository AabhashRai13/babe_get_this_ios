import SwiftUI

/// How the list detail screen moves when an item is ticked: the circle pops, then the row travels.
/// Under Reduce Motion neither happens and only the fade is left.
enum ListDetailMotion {
    static let tickPeakHold: Duration = .milliseconds(120)

    static func tickPeakScale(reduceMotion: Bool) -> CGFloat {
        reduceMotion ? 1 : 1.15
    }

    static func tickPop(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : spring(stiffness: 1500, dampingRatio: 0.5)
    }

    static func rowMove(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : spring(stiffness: 400, dampingRatio: 1)
    }

    /// The colour and strikethrough change. A fade is not motion, so Reduce Motion keeps it.
    static func tickFade(reduceMotion: Bool) -> Animation {
        .easeOut(duration: 0.22)
    }

    static let barTitleFade = Animation.easeInOut(duration: 0.15)

    static func snackbarSlideEdge(reduceMotion: Bool) -> Edge? {
        reduceMotion ? nil : .bottom
    }

    static func snackbarTransition(reduceMotion: Bool) -> AnyTransition {
        guard let edge = snackbarSlideEdge(reduceMotion: reduceMotion) else { return .opacity }
        return .move(edge: edge).combined(with: .opacity)
    }

    private static func spring(stiffness: Double, dampingRatio: Double) -> Animation {
        .interpolatingSpring(stiffness: stiffness, damping: 2 * dampingRatio * sqrt(stiffness))
    }
}
