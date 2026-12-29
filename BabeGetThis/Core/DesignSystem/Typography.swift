import SwiftUI

extension View {
    func bgtTypography() -> some View {
        fontDesign(.rounded)
    }
}

/// Rounds the navigation bar's titles, which `fontDesign` does not reach.
@MainActor
enum NavigationBarTypography {
    static var largeTitleFont: UIFont { roundedFont(.largeTitle, weight: .bold) }
    static var titleFont: UIFont { roundedFont(.headline, weight: .semibold) }

    /// Call once the app is running, for the reason `BackChevron.install()` gives.
    static func apply() {
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: largeTitleFont]
        UINavigationBar.appearance().titleTextAttributes = [.font: titleFont]
    }

    private static func roundedFont(_ style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont {
        let preferred = UIFont.preferredFont(forTextStyle: style).fontDescriptor
        let rounded = preferred.withDesign(.rounded) ?? preferred
        let weighted = rounded.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: weighted, size: 0)
    }
}
