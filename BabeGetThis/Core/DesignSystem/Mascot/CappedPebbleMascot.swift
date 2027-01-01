import SwiftUI

/// A pebble whose height follows the text size, up to the first accessibility size, so it never
/// crowds out the words and buttons under it.
struct CappedPebbleMascot: View {
    let look: PebbleLook
    var hearts = false
    let height: CGFloat

    var body: some View {
        ScaledPebbleMascot(look: look, hearts: hearts, height: height)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Apart from `CappedPebbleMascot` because a view's own `@ScaledMetric` ignores a cap set in its body.
private struct ScaledPebbleMascot: View {
    private let look: PebbleLook
    private let hearts: Bool
    @ScaledMetric private var height: CGFloat

    init(look: PebbleLook, hearts: Bool, height: CGFloat) {
        self.look = look
        self.hearts = hearts
        _height = ScaledMetric(wrappedValue: height, relativeTo: .largeTitle)
    }

    var body: some View {
        PebbleMascot(look, hearts: hearts)
            .frame(height: height)
    }
}
