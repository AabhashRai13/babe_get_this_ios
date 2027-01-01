import SwiftUI
import XCTest
@testable import BabeGetThis

final class TabPillMotionTests: XCTestCase {
    func testWithMotionThePillSlidesOnASpringAndOnlyTheNewTabBounces() {
        let motion = TabPillMotion(reduceMotion: false)
        XCTAssertTrue(motion.slidesPill)
        XCTAssertTrue(motion.slidesPanes)
        XCTAssertEqual(motion.animation, .spring(response: 0.3, dampingFraction: 0.8))
        XCTAssertEqual(motion.tabToBounce(from: .active, to: .completed), .completed)
        XCTAssertEqual(motion.tabToBounce(from: .completed, to: .active), .active)
    }

    func testTappingTheSelectedTabBouncesNothing() {
        XCTAssertNil(TabPillMotion(reduceMotion: false).tabToBounce(from: .active, to: .active))
    }

    func testUnderReduceMotionNothingSlidesOrBouncesAndThePillCrossFades() {
        let motion = TabPillMotion(reduceMotion: true)
        XCTAssertFalse(motion.slidesPill)
        XCTAssertFalse(motion.slidesPanes)
        XCTAssertEqual(motion.animation, .easeInOut(duration: 0.2))
        XCTAssertNil(motion.tabToBounce(from: .active, to: .completed))
    }
}

@MainActor
final class TabPillRowTests: XCTestCase {
    func testOnlyTheSelectedTabIsSelected() throws {
        let hosted = HostedView(TabPillRow(selected: .active) { _ in })
        XCTAssertTrue(try isSelected("Active", in: hosted))
        XCTAssertFalse(try isSelected("Completed", in: hosted))
    }

    func testTheSelectedTraitFollowsATap() throws {
        let hosted = HostedView(SwitchingTabPillRow())

        try hosted.activateLast("Completed")
        hosted.waitUntil { (try? isSelected("Completed", in: hosted)) == true }

        XCTAssertTrue(try isSelected("Completed", in: hosted))
        XCTAssertFalse(try isSelected("Active", in: hosted))
    }

    private func isSelected(_ label: String, in hosted: HostedView) throws -> Bool {
        try XCTUnwrap(hosted.element(labelled: label)).accessibilityTraits.contains(.selected)
    }
}

private struct SwitchingTabPillRow: View {
    @State private var selected = ListsViewModel.Tab.active

    var body: some View {
        TabPillRow(selected: selected) { selected = $0 }
    }
}
