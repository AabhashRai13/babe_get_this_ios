import AuthenticationServices
import SwiftUI
import XCTest
@testable import BabeGetThis

/// What the auth screens look like in a window, on large and small iPhones.
@MainActor
final class AuthLayoutTests: XCTestCase {
    private var app: AppHost!

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    // Apple wants its button in sight without scrolling (Human Interface Guidelines, Sign in with Apple).
    func testTheAppleButtonIsInFullViewOnEveryIPhone() async throws {
        for (name, size) in Self.sheetSizes {
            app = try await AppHost(hosting: NavigationStack { LoginView(viewModel: AppContainer.preview.makeLoginViewModel()) })
            app.window.frame = CGRect(origin: CGPoint(x: 0, y: Self.sheetTop), size: size)
            await app.waitUntil("\(name): the Apple button at \(String(describing: appleButton)) is below \(String(describing: footerTop))") {
                guard let appleButton, let footerTop else { return false }
                return appleButton.maxY <= footerTop
            }
            app.close()
        }
    }

    func testTheKeyboardLeavesNoWhiteBehindIt() async throws {
        app = try await AppHost(hosting: AuthSheet(flow: AuthFlow(start: .forgotPassword, below: .lists)) { _ in }
            .environment(AppContainer.preview))
        await app.waitFor(AuthCopy.resetPassword)
        showKeyboard()
        try await Task.sleep(for: .milliseconds(600))
        let image = picture()
        let background = try XCTUnwrap(image.pixel(atFraction: CGPoint(x: 0.02, y: 0.4)))
        for height in [0.7, 0.85, 0.99] {
            let behindTheKeyboard = try XCTUnwrap(image.pixel(atFraction: CGPoint(x: 0.02, y: height)))
            XCTAssertTrue(behindTheKeyboard.isClose(to: background), "\(behindTheKeyboard) at \(height), not \(background)")
        }
    }

    // MARK: - Helpers

    /// Below the status bar, as a sheet is.
    private static let sheetTop: CGFloat = 72

    /// The sheet's size, from the top of its bar: an iPhone SE, a 17e and an 18 Pro.
    private static let sheetSizes = [
        ("iPhone SE", CGSize(width: 375, height: 637)),
        ("iPhone 17e", CGSize(width: 390, height: 787)),
        ("iPhone 18 Pro", CGSize(width: 402, height: 802)),
    ]

    private var appleButton: CGRect? {
        Self.first(ASAuthorizationAppleIDButton.self, in: app.window).map { $0.convert($0.bounds, to: $0.window?.screen.coordinateSpace ?? $0) }
    }

    private var footerTop: CGFloat? { app.element(LoginScreenCopy.signUp)?.accessibilityFrame.minY }

    private static func first<V: UIView>(_ type: V.Type, in view: UIView) -> V? {
        view as? V ?? view.subviews.lazy.compactMap { first(type, in: $0) }.first
    }

    private func showKeyboard() {
        let screen = app.window.bounds
        let frame = CGRect(x: 0, y: screen.height - 340, width: screen.width, height: 340)
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification,
                     UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardDidChangeFrameNotification] {
            NotificationCenter.default.post(name: name, object: app.window.screen, userInfo: [
                UIResponder.keyboardFrameBeginUserInfoKey: frame.offsetBy(dx: 0, dy: 340),
                UIResponder.keyboardFrameEndUserInfoKey: frame,
                UIResponder.keyboardAnimationDurationUserInfoKey: 0.0,
                UIResponder.keyboardAnimationCurveUserInfoKey: 7,
                UIResponder.keyboardIsLocalUserInfoKey: true,
            ])
        }
    }

    private func picture() -> UIImage {
        UIGraphicsImageRenderer(bounds: app.window.bounds).image { _ in
            app.window.drawHierarchy(in: app.window.bounds, afterScreenUpdates: true)
        }
    }
}
