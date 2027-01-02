import SwiftUI
import XCTest
@testable import BabeGetThis

@MainActor
final class AddItemSheetTests: XCTestCase {
    func testEveryFieldShowsItsLabel() {
        let hosted = HostedView(AddItemSheet { _, _ in true })
        for label in ["Item name", "Quantity (required)", "Category (optional)", "Shop (optional)", "Note (optional)"] {
            XCTAssertTrue(hosted.labels.contains { $0.contains(label) }, "missing \(label) in \(hosted.labels)")
        }
    }

    func testAddIsDisabledWhileTheDraftIsBlank() throws {
        let hosted = HostedView(AddItemSheet { _, _ in true })
        let add = try XCTUnwrap(hosted.element(withIdentifier: "add-item-confirm"))
        XCTAssertTrue(add.accessibilityTraits.contains(.notEnabled))
    }

    func testEditModeSaysSave() {
        let milk = ShoppingItem(id: "a", name: "Milk", quantity: "1")
        let hosted = HostedView(AddItemSheet(editing: milk) { _, _ in true })
        XCTAssertNotNil(hosted.element(labelled: "Save"))
    }

    func testBothButtonsAreThereAtTheLargestTextSize() {
        let hosted = HostedView(AddItemSheet { _, _ in true }.environment(\.dynamicTypeSize, .accessibility5))
        XCTAssertNotNil(hosted.element(withIdentifier: "add-item-confirm"))
        XCTAssertNotNil(hosted.element(labelled: "Cancel"))
    }

    func testEachFieldIsAnnouncedOnce() {
        let hosted = HostedView(AddItemSheet { _, _ in true })
        for label in ["Item name", "Quantity (required)", "Category (optional)", "Shop (optional)", "Note (optional)"] {
            XCTAssertEqual(hosted.labels.filter { $0 == label }.count, 1, "\(label) in \(hosted.labels)")
        }
    }

    func testTheOpenCategoryPickerKeepsItsOwnNames() throws {
        let hosted = HostedView(AddItemSheet { _, _ in true })
        try hosted.activateLast(String(localized: .categoryShowOptions))
        hosted.waitUntil { hosted.labels.contains(CategoryPickerModel.noneTitle) }

        XCTAssertNotNil(hosted.element(labelled: String(localized: .categoryHideOptions)), "labels: \(hosted.labels)")
        for option in [CategoryPickerModel.noneTitle, CategoryPickerModel.otherTitle, "Appliances"] {
            XCTAssertTrue(hosted.labels.contains(option), "missing \(option) in \(hosted.labels)")
        }
        XCTAssertEqual(hosted.labels.filter { $0 == "Category (optional)" }.count, 1, "labels: \(hosted.labels)")
    }

    func testANewCategoryIsNamedApartFromTheCategoryField() throws {
        let hosted = HostedView(AddItemSheet { _, _ in true })
        try hosted.activateLast(String(localized: .categoryShowOptions))
        // A shipped category is called "Other" too; the choice that asks for a new one comes last.
        try hosted.activateLast(CategoryPickerModel.otherTitle)
        hosted.waitUntil { hosted.labels.contains(CategoryPickerModel.newCategoryLabel) }

        let category = try XCTUnwrap(hosted.element(labelled: "Category (optional)"))
        XCTAssertEqual(category.accessibilityValue, CategoryPickerModel.otherTitle)
        XCTAssertTrue(hosted.labels.contains(CategoryPickerModel.newCategoryLabel), "labels: \(hosted.labels)")
    }
}
