import UIKit
import XCTest

extension UIWindow {
    /// A finger tap through UIKit's own event delivery. UIKit has no public way to make a touch
    /// and there is no UI test target, so this uses the private calls KIF uses.
    func tap(at point: CGPoint) async throws {
        let touch = UITouch()
        touch.setValue(self, forKey: "window")
        touch.setValue(hitTest(point, with: nil), forKey: "view")
        touch.setValue(1, forKey: "tapCount")
        touch.setLocation(point)
        try touch.perform(NSSelectorFromString("_setResponder:"), with: responder(at: point))
        for phase in [UITouch.Phase.began, .ended] {
            touch.setValue(phase.rawValue, forKey: "phase")
            touch.setValue(ProcessInfo.processInfo.systemUptime, forKey: "timestamp")
            try touch.deliver(FingerEvent.make(at: point, isTouching: phase == .began))
            // A finger stays down a moment; both phases in one turn of the run loop are no tap.
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// SwiftUI's own gestures hang on a responder that is not a view: `hitTest` can't return it,
    /// but the hosting view can. The containers inside a scroll view answer too, with a
    /// neighbour's gestures, so the outermost answer counts. A text field handles its own touches.
    private func responder(at point: CGPoint) throws -> UIResponder {
        let touched = try XCTUnwrap(hitTest(point, with: nil), "nothing to touch at \(point)")
        if touched is UITextInput { return touched }
        let answers = try sequence(first: touched, next: \.superview).compactMap { view in
            try view.gestureResponder(at: view.convert(point, from: self))
        }
        return answers.last ?? touched
    }
}

private extension UIView {
    func gestureResponder(at point: CGPoint) throws -> UIResponder? {
        let contextClass: AnyObject = try XCTUnwrap(NSClassFromString("_UIHitTestContext"))
        let makeContext = NSSelectorFromString("contextWithPoint:radius:")
        typealias MakeContext = @convention(c) (AnyObject, Selector, CGPoint, CGFloat) -> AnyObject
        let context = unsafeBitCast(contextClass.method(for: makeContext), to: MakeContext.self)(
            contextClass, makeContext, point, 0)
        return perform(NSSelectorFromString("_hitTestWithContext:"), with: context)?.takeUnretainedValue() as? UIResponder
    }
}

@MainActor
private extension UITouch {
    func setLocation(_ point: CGPoint) {
        let selector = NSSelectorFromString("_setLocationInWindow:resetPrevious:")
        typealias Setter = @convention(c) (AnyObject, Selector, CGPoint, Bool) -> Void
        unsafeBitCast(method(for: selector), to: Setter.self)(self, selector, point, true)
    }

    func deliver(_ finger: CFTypeRef) throws {
        let app = UIApplication.shared
        let event = try XCTUnwrap(app.perform(NSSelectorFromString("_touchesEvent"))?.takeUnretainedValue() as? UIEvent)
        event.perform(NSSelectorFromString("_clearTouches"))
        event.perform(NSSelectorFromString("_setHIDEvent:"), with: finger)
        perform(NSSelectorFromString("_setHidEvent:"), with: finger)
        let selector = NSSelectorFromString("_addTouch:forDelayedDelivery:")
        typealias Add = @convention(c) (AnyObject, Selector, UITouch, Bool) -> Void
        unsafeBitCast(event.method(for: selector), to: Add.self)(event, selector, self, false)
        app.sendEvent(event)
    }
}

/// The hardware event UIKit expects behind a touch.
private enum FingerEvent {
    private typealias MakeHand = @convention(c) (
        CFAllocator?, UInt64, UInt32, UInt32, UInt32, UInt32, UInt32,
        Double, Double, Double, Double, Double, Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>
    private typealias MakeFinger = @convention(c) (
        CFAllocator?, UInt64, UInt32, UInt32, UInt32,
        Double, Double, Double, Double, Double, Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>
    private typealias Append = @convention(c) (CFTypeRef, CFTypeRef, UInt32) -> Void

    private static let handTransducer: UInt32 = 3
    private static let rangeAndTouchChanged: UInt32 = 0b11

    static func make(at point: CGPoint, isTouching: Bool) throws -> CFTypeRef {
        let makeHand = try function("IOHIDEventCreateDigitizerEvent", as: MakeHand.self)
        let makeFinger = try function("IOHIDEventCreateDigitizerFingerEvent", as: MakeFinger.self)
        let append = try function("IOHIDEventAppendEvent", as: Append.self)
        let now = mach_absolute_time()
        let hand = makeHand(nil, now, handTransducer, 0, 0, rangeAndTouchChanged, 0,
                            0, 0, 0, 0, 0, isTouching, isTouching, 0).takeRetainedValue()
        let finger = makeFinger(nil, now, 1, 2, rangeAndTouchChanged,
                                point.x, point.y, 0, 0, 0, isTouching, isTouching, 0).takeRetainedValue()
        append(hand, finger, 0)
        return hand
    }

    private static func function<F>(_ name: String, as type: F.Type) throws -> F {
        let kit = try XCTUnwrap(dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW))
        return unsafeBitCast(try XCTUnwrap(dlsym(kit, name), "no \(name)"), to: type)
    }
}
