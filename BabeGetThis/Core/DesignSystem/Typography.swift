import SwiftUI

extension View {
    func bgtTypography() -> some View {
        fontDesign(.rounded)
    }
}

/// Rounds the navigation bar's titles, which `fontDesign` does not reach.
@MainActor
enum NavigationBarTypography {
    static var largeTitleFont: UIFont { largeTitleFont(for: currentCategory) }
    static var titleFont: UIFont { titleFont(for: currentCategory) }

    static func largeTitleFont(for category: UIContentSizeCategory) -> UIFont {
        roundedFont(.largeTitle, weight: .bold, for: category)
    }

    static func titleFont(for category: UIContentSizeCategory) -> UIFont {
        roundedFont(.headline, weight: .semibold, for: category)
    }

    /// Call once the app is running, for the reason `BackChevron.install()` gives.
    static func apply() {
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: largeTitleFont]
        UINavigationBar.appearance().titleTextAttributes = [.font: titleFont]
    }

    private static var currentCategory: UIContentSizeCategory {
        UIApplication.shared.preferredContentSizeCategory
    }

    // UIKit draws a set title font as given, and a bar does not grow to fit it.
    private static let largestCategory = UIContentSizeCategory.extraExtraExtraLarge

    private static func roundedFont(_ style: UIFont.TextStyle, weight: UIFont.Weight,
                                    for category: UIContentSizeCategory) -> UIFont {
        let capped = category > largestCategory ? largestCategory : category
        let traits = UITraitCollection(preferredContentSizeCategory: capped)
        let preferred = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).fontDescriptor
        let rounded = preferred.withDesign(.rounded) ?? preferred
        let weighted = rounded.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: weighted, size: 0)
    }
}
