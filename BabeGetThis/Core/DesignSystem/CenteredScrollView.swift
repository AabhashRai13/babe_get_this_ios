import SwiftUI

/// Centred while it fits, scrolling once it is taller than the space it has.
struct CenteredScrollView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { area in
            ScrollView {
                content.frame(minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}
