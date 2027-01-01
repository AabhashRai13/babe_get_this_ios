import Foundation

/// Shared spacing and corner radii, matching the Android screens.
enum AppMetrics {
    static let screenPadding: CGFloat = 16
    static let welcomePadding: CGFloat = 24

    static let cardRadius: CGFloat = 20
    static let buttonRadius: CGFloat = 16
    static let tileRadius: CGFloat = 14
    static let smallRadius: CGFloat = 8

    static let cardBorderWidth: CGFloat = 0.5
    static let cardBorderOpacity: Double = 0.6

    static let pressedScale: CGFloat = 0.97
    static let pressedOpacity: Double = 0.85
    static let longPressDuration: TimeInterval = 0.5

    static let buttonHeight: CGFloat = 56
    static let minTapTarget: CGFloat = 44
    static let listTileSize: CGFloat = 48
    static let iconTileSize: CGFloat = 32
    static let settingsRowPadding: CGFloat = 20
    static let headerSpacing: CGFloat = 12

    static let sheetRadius: CGFloat = 28
    static let sheetPadding: CGFloat = 24
    static let sheetSpacing: CGFloat = 16
    /// What a large sheet leaves above itself.
    static let sheetTopGap: CGFloat = 10

    /// Between the pebble, the words and the button of an empty state.
    static let emptyStateSpacing: CGFloat = 16
    static let emptyStateTitleSpacing: CGFloat = 8
    /// What an empty state's button stands off from the words, on top of `emptyStateSpacing`.
    static let emptyStateButtonGap: CGFloat = 8
    static let emptyStateButtonLabelPadding: CGFloat = 8

    static let fieldMinHeight: CGFloat = 52
    static let fieldPadding: CGFloat = 12
    static let fieldLabelSpacing: CGFloat = 4
    static let fieldIconWidth: CGFloat = 24
    static let optionRowPadding: CGFloat = 6
    static let fieldBorderWidth: CGFloat = 1
    static let fieldBorderOpacity: Double = 0.5

    /// Round FAB (the list detail voice FAB, Android `SmallFloatingActionButton`). Android's is
    /// 40dp; 48 keeps the iOS 44pt minimum touch target.
    static let smallFABSize: CGFloat = 48
    /// Gap between stacked FABs (Android `Arrangement.spacedBy(12.dp)`).
    static let fabSpacing: CGFloat = 12
    /// FAB shadow, shared by `TonalFABStyle` and the round FAB.
    static let fabShadowRadius: CGFloat = 8
    static let fabShadowY: CGFloat = 3
}
