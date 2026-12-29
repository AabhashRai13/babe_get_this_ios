import SwiftUI

/// One accent chevron for every back button. The system one ignores SwiftUI's tint, so it is
/// handed over already coloured, and the buttons this app draws use the same image.
@MainActor
enum BackChevron {
    static let image: UIImage = UIImage(
        systemName: "chevron.backward",
        withConfiguration: UIImage.SymbolConfiguration(weight: .semibold))!
        .withTintColor(AppColors.primaryUIColor, renderingMode: .alwaysOriginal)

    static var label: some View {
        Image(uiImage: image).flipsForRightToLeftLayoutDirection(true)
    }

    /// Call once the app is running: touching a bar's appearance from `App.init` turns the
    /// accent colour system blue everywhere.
    static func install() {
        UINavigationBar.appearance().backIndicatorImage = image
        UINavigationBar.appearance().backIndicatorTransitionMaskImage = image
    }
}
