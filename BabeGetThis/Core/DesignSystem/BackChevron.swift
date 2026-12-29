import UIKit

/// The system back button ignores SwiftUI's tint, so its chevron is handed over already coloured.
/// Install it once the app is running: touching a bar's appearance from `App.init` turns the
/// accent colour system blue everywhere.
@MainActor
enum BackChevron {
    static func install() {
        let chevron = UIImage(systemName: "chevron.backward",
                              withConfiguration: UIImage.SymbolConfiguration(weight: .semibold))?
            .withTintColor(UIColor(resource: .accent), renderingMode: .alwaysOriginal)
        UINavigationBar.appearance().backIndicatorImage = chevron
        UINavigationBar.appearance().backIndicatorTransitionMaskImage = chevron
    }
}
