import SwiftUI
import XCTest
@testable import BabeGetThis

final class PressFeedbackTests: XCTestCase {
    func testRestingLookIsUntouched() {
        XCTAssertEqual(PressLook(isPressed: false, reduceMotion: false).scale, 1)
        XCTAssertEqual(PressLook(isPressed: false, reduceMotion: false).opacity, 1)
        XCTAssertEqual(PressLook(isPressed: false, reduceMotion: true), PressLook(isPressed: false, reduceMotion: false))
    }

    func testPressedShrinks() {
        let look = PressLook(isPressed: true, reduceMotion: false)
        XCTAssertEqual(look.scale, AppMetrics.pressedScale)
        XCTAssertEqual(look.opacity, 1)
    }

    func testPressedUnderReduceMotionDimsInsteadOfShrinking() {
        let look = PressLook(isPressed: true, reduceMotion: true)
        XCTAssertEqual(look.scale, 1)
        XCTAssertEqual(look.opacity, AppMetrics.pressedOpacity)
    }
}

final class PressInteractionTests: XCTestCase {
    func testATapIsATap() {
        var press = PressInteraction()
        press.pressingChanged(true)
        XCTAssertTrue(press.isPressed)
        press.pressingChanged(false)
        XCTAssertFalse(press.isPressed)
        XCTAssertEqual(press.tapRecognised(), .tap)
    }

    func testATapThatNeverReportedPressingStillTaps() {
        var press = PressInteraction()
        XCTAssertEqual(press.tapRecognised(), .tap)
    }

    func testALongPressIsNotAlsoATap() {
        var press = PressInteraction()
        press.pressingChanged(true)
        XCTAssertEqual(press.longPressRecognised(), .longPress)
        press.pressingChanged(false)
        XCTAssertEqual(press.tapRecognised(), .none)
    }

    func testOneLongPressPerTouch() {
        var press = PressInteraction()
        press.pressingChanged(true)
        _ = press.longPressRecognised()
        XCTAssertEqual(press.longPressRecognised(), .none)
    }

    func testTheNextTouchTapsAgain() {
        var press = PressInteraction()
        press.pressingChanged(true)
        _ = press.longPressRecognised()
        press.pressingChanged(false)
        press.pressingChanged(true)
        press.pressingChanged(false)
        XCTAssertEqual(press.tapRecognised(), .tap)
    }

    func testAPressCancelledByAScrollOrSwipeEndsThePressedLook() {
        var press = PressInteraction()
        press.pressingChanged(true)
        press.pressingChanged(false)
        XCTAssertFalse(press.isPressed)  // SwiftUI recognised no tap, so no outcome is asked for
    }
}

@MainActor
final class PressFeedbackHostedTests: XCTestCase {
    func testVoiceOverActivationTapsAndNeverLongPresses() throws {
        var taps = 0
        var longPresses = 0
        let hosted = HostedView(Text("Milk").pressFeedback(onTap: { taps += 1 }, onLongPress: { longPresses += 1 }))
        XCTAssertTrue(try XCTUnwrap(hosted.element(labelled: "Milk")).accessibilityActivate())
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(longPresses, 0)
    }

    func testInsideASwipeableCardTheSwipeActionsAndTheTapBothWork() throws {
        var taps = 0
        var deletes = 0
        let hosted = HostedView(SwipeableCard(onSwipeLeft: { deletes += 1 }, haptics: RecordingHapticPlayer()) {
            Text("Milk").pressFeedback(onTap: { taps += 1 })
        })
        let card = try XCTUnwrap(hosted.element(labelled: "Milk"))
        XCTAssertEqual((card.accessibilityCustomActions ?? []).map(\.name), ["Delete"])
        XCTAssertTrue(card.accessibilityActivate())
        XCTAssertEqual(taps, 1)
        XCTAssertEqual(deletes, 0)
    }

    func testActivatingTheTickOfAnItemCardDoesNotOpenTheEditor() throws {
        var ticks = 0
        var edits = 0
        let item = ShoppingItem(id: "a", name: "Milk", quantity: "1")
        let hosted = HostedView(ItemCardView(item: item, isPickedUp: false, onTick: { ticks += 1 },
                                             onEdit: { edits += 1 }))

        let tickLabel = String(localized: .itemMarkNamedPickedUp("Milk"))
        XCTAssertTrue(try XCTUnwrap(hosted.element(labelled: tickLabel)).accessibilityActivate())
        XCTAssertEqual(ticks, 1)
        XCTAssertEqual(edits, 0)

        let name = try XCTUnwrap(hosted.elements.first { $0.accessibilityLabel == "Milk" })
        XCTAssertTrue(name.accessibilityActivate())
        XCTAssertEqual(ticks, 1)
        XCTAssertEqual(edits, 1)
    }
}
