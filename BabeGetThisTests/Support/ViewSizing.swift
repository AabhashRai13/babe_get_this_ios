import SwiftUI
import UIKit

/// The size `view` asks for at a text size, offered `width` and unlimited height.
@MainActor
func size<V: View>(of view: V, at type: DynamicTypeSize, width: CGFloat = 370) -> CGSize {
    let host = UIHostingController(rootView: view.environment(\.dynamicTypeSize, type))
    return host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
}
