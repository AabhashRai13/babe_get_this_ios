import SwiftUI

/// Colours the system back chevron, which ignores SwiftUI's tint.
@MainActor
enum BackChevron {
    static let image: UIImage = UIImage(
        systemName: "chevron.backward",
        withConfiguration: UIImage.SymbolConfiguration(weight: .semibold))!
        .withTintColor(AppColors.primaryUIColor, renderingMode: .alwaysOriginal)

    /// Call once the app is running: touching a bar's appearance from `App.init` turns the
    /// accent colour system blue everywhere.
    static func install() {
        UINavigationBar.appearance().backIndicatorImage = image
        UINavigationBar.appearance().backIndicatorTransitionMaskImage = image
    }
}
