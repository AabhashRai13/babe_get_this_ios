import SwiftUI
import UIKit

extension View {
    /// Keeps "back" at the screen's edge while this screen is on top. From iOS 26 a right swipe anywhere
    /// goes back, and a list whose cards swipe right themselves would sometimes close instead.
    func edgeOnlySwipeBack() -> some View {
        background(EdgeOnlySwipeBack().accessibilityHidden(true))
    }
}

private struct EdgeOnlySwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            setSwipeFromAnywhere(enabled: false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            setSwipeFromAnywhere(enabled: true)
        }

        private func setSwipeFromAnywhere(enabled: Bool) {
            guard #available(iOS 26, *) else { return }
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = enabled
        }
    }
}
