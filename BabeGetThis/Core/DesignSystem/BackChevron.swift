import SwiftUI

/// Colours the system back chevron, which ignores SwiftUI's tint from iOS 26 on.
@MainActor
enum BackChevron {
    static let image: UIImage = UIImage(
        systemName: "chevron.backward",
        withConfiguration: UIImage.SymbolConfiguration(weight: .semibold))!
        .withTintColor(AppColors.primaryUIColor, renderingMode: .alwaysOriginal)

    /// Call once the app is running: touching a bar's appearance from `App.init` turns the
    /// accent colour system blue everywhere.
    static func install() {
        guard #available(iOS 26, *) else { return }
        UINavigationBar.appearance().backIndicatorImage = image
        UINavigationBar.appearance().backIndicatorTransitionMaskImage = image
    }
}
