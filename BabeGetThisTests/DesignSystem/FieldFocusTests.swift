import SwiftUI
import UIKit
import XCTest
@testable import BabeGetThis

/// A finger tap anywhere in a field's box focuses the field, not only one on its line of text.
@MainActor
final class FieldFocusTests: XCTestCase {
    private var app: AppHost!

    override func tearDown() async throws {
        app?.close()
        app = nil
    }

    func testTappingBelowTheTextFocusesEachFieldOfTheAddItemSheet() async throws {
        try await host(AddItemSheet { _, _ in true }, fieldCount: 5)
        for index in [1, 2, 3, 4, 0] {
            try await assertATapFocuses(field: index, at: Self.belowTheText)
        }
    }

    func testTappingTheTextFocusesTheField() async throws {
        try await host(AddItemSheet { _, _ in true }, fieldCount: 5)
        try await assertATapFocuses(field: 1, at: Self.onTheText)
    }

    func testTappingTheIconFocusesTheField() async throws {
        try await host(AddItemSheet { _, _ in true }, fieldCount: 5)
        try await assertATapFocuses(field: 1, at: Self.onTheIcon)
    }

    func testTappingBelowTheTextFocusesTheListNameField() async throws {
        try await host(CreateListDialog(onDismiss: {}, onConfirm: { _ in }), fieldCount: 1)
        try await assertATapFocuses(field: 0, at: Self.belowTheText)
    }

    func testTappingBelowTheTextFocusesTheJoinCodeField() async throws {
        try await host(JoinListDialog(model: JoinListViewModel(), error: nil, isJoining: false,
                                      onDismiss: {}, onJoin: { _ in }), fieldCount: 1)
        try await assertATapFocuses(field: 0, at: Self.belowTheText)
    }

    func testTheLoginFieldsFocusAndTheShowButtonStillWorks() async throws {
        try await host(LoginView(viewModel: AppContainer.preview.makeLoginViewModel()), fieldCount: 2,
                       focusesOnAppear: false)
        try await assertATapFocuses(field: 0, at: Self.belowTheText)
        try await assertATapFocuses(field: 1, at: Self.belowTheText)

        try await tapElement(AuthCopy.visibilityToggleLabel(isVisible: false))
        await app.waitFor(AuthCopy.visibilityToggleLabel(isVisible: true))
    }

    func testTheCategoryChevronAndOptionsStillTakeTheirOwnTaps() async throws {
        try await host(AddItemSheet { _, _ in true }, fieldCount: 5)
        try await tapElement(String(localized: .categoryShowOptions))
        // On a small screen the keyboard and the pinned actions cover every category after the first.
        let firstCategory = "Accessories & Jewelry"
        await app.waitFor(firstCategory)
        XCTAssertFalse(fields[2].isFirstResponder)

        let option = try XCTUnwrap(app.element(firstCategory)).accessibilityFrame
        try await app.window.tap(at: CGPoint(x: option.maxX - 8, y: option.midY))

        await app.waitUntil("the option was not picked") { (self.fields[2] as? UITextField)?.text == firstCategory }
    }

    func testTheCategoryOptionsTakeTapsBetweenTheirNames() async throws {
        try await host(AddItemSheet { _, _ in true }, fieldCount: 5)
        try await tapElement(String(localized: .categoryShowOptions))
        await app.waitFor(CategoryPickerModel.noneTitle)

        let elements = HostedView.elements(under: app.window)
        let none = try XCTUnwrap(elements.firstIndex { $0.accessibilityLabel == CategoryPickerModel.noneTitle })
        let next = elements[none + 1]
        XCTAssertEqual(elements[none].accessibilityFrame.maxY, next.accessibilityFrame.minY, accuracy: 0.5)
        try await app.window.tap(at: CGPoint(x: next.accessibilityFrame.maxX - 4, y: next.accessibilityFrame.minY + 2))

        await app.waitUntil("\(next.accessibilityLabel ?? "") was not picked") {
            (self.fields[2] as? UITextField)?.text == next.accessibilityLabel
        }
    }

    func testTheCategoryChevronTakesTapsAroundItsGlyph() async throws {
        try await host(AddItemSheet { _, _ in true }, fieldCount: 5)
        let chevron = try XCTUnwrap(app.element(String(localized: .categoryShowOptions))).accessibilityFrame
        XCTAssertGreaterThanOrEqual(chevron.width, AppMetrics.minTapTarget)
        XCTAssertGreaterThanOrEqual(chevron.height, AppMetrics.minTapTarget)

        try await app.window.tap(at: CGPoint(x: chevron.minX + 4, y: chevron.maxY - 4))

        await app.waitFor(String(localized: .categoryHideOptions))
    }

    func testTheAddItemFieldsStartTheirTextOnOneLine() async throws {
        try await host(AddItemSheet { _, _ in true }, fieldCount: 5)
        let starts = fields.map { $0.convert($0.bounds, to: app.window).minX }
        for start in starts { XCTAssertEqual(start, starts[0], accuracy: 0.5, "starts: \(starts)") }
    }

    // MARK: - Helpers

    private static func belowTheText(_ text: CGRect) -> CGPoint { CGPoint(x: text.midX, y: text.maxY + 10) }
    private static func onTheText(_ text: CGRect) -> CGPoint { CGPoint(x: text.midX, y: text.midY) }
    private static func onTheIcon(_ text: CGRect) -> CGPoint { CGPoint(x: text.minX - 18, y: text.midY) }

    private func host(_ view: some View, fieldCount: Int, focusesOnAppear: Bool = true) async throws {
        app = try await AppHost(hosting: view)
        await app.waitUntil("never saw \(fieldCount) fields") { self.fields.count == fieldCount }
        guard focusesOnAppear else { return }
        // Focus on appear must have landed, or it could pass for the tap's.
        await app.waitUntil("the first field never took focus") { self.fields[0].isFirstResponder }
    }

    private func assertATapFocuses(field index: Int, at point: (CGRect) -> CGPoint,
                                   file: StaticString = #filePath, line: UInt = #line) async throws {
        app.window.endEditing(true)
        await app.waitUntil("field \(index) kept focus", file: file, line: line) { !self.fields[index].isFirstResponder }
        let field = fields[index]
        try await app.window.tap(at: point(field.convert(field.bounds, to: app.window)))
        await app.waitUntil("the tap did not focus field \(index)", file: file, line: line) {
            self.fields[index].isFirstResponder
        }
    }

    private func tapElement(_ label: String) async throws {
        let frame = try XCTUnwrap(app.element(label)).accessibilityFrame
        try await app.window.tap(at: CGPoint(x: frame.midX, y: frame.midY))
    }

    /// The text fields from top to bottom; a multi-line one is a `UITextView`.
    private var fields: [UIView] { Self.fields(in: app.window) }

    private static func fields(in view: UIView) -> [UIView] {
        if view is UITextField || view is UITextView { return [view] }
        return view.subviews.flatMap(fields)
    }
}
