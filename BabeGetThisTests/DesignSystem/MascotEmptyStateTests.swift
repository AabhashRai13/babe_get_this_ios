import SwiftUI
import XCTest
@testable import BabeGetThis

@MainActor
final class MascotEmptyStateTests: XCTestCase {
    func testVoiceOverReadsTheTextAndTheButtonOnly() {
        let action = EmptyStateAction(title: "Add first item", identifier: "x", perform: {})
        let hosted = HostedView(MascotEmptyState(look: PebbleLook(), title: "List created!",
                                                 message: "Add your first item to get started", action: action))
        XCTAssertEqual(hosted.labels, ["List created!", "Add your first item to get started", "Add first item"])
    }

    func testTheButtonRunsItsAction() throws {
        var taps = 0
        let action = EmptyStateAction(title: "Add first item", identifier: "x", perform: { taps += 1 })
        let hosted = HostedView(MascotEmptyState(look: PebbleLook(), message: "m", action: action))
        XCTAssertTrue(try XCTUnwrap(hosted.element(labelled: "Add first item")).accessibilityActivate())
        XCTAssertEqual(taps, 1)
    }

    func testTheMascotGrowsUpToTheFirstAccessibilitySize() {
        let mascot = CappedPebbleMascot(look: PebbleLook(), height: 140)
        XCTAssertEqual(size(of: mascot, at: .large).height, 140, accuracy: 0.5)
        XCTAssertGreaterThan(size(of: mascot, at: .accessibility1).height, size(of: mascot, at: .large).height)
        XCTAssertEqual(size(of: mascot, at: .accessibility5).height,
                       size(of: mascot, at: .accessibility1).height, accuracy: 0.5)
    }
}
