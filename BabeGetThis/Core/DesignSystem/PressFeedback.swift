import SwiftUI

/// How a pressable view looks: it shrinks under the finger, or dims under Reduce Motion.
struct PressLook: Equatable {
    let scale: CGFloat
    let opacity: Double

    init(isPressed: Bool, reduceMotion: Bool) {
        scale = isPressed && !reduceMotion ? AppMetrics.pressedScale : 1
        opacity = isPressed && reduceMotion ? AppMetrics.pressedOpacity : 1
    }
}

/// Decides what one touch becomes. SwiftUI reports the press, the long press and the tap
/// separately; this makes sure a touch that long-pressed never also taps.
struct PressInteraction: Equatable {
    enum Outcome: Equatable { case none, tap, longPress }

    private(set) var isPressed = false
    private var hasLongPressed = false

    mutating func pressingChanged(_ isPressing: Bool) {
        isPressed = isPressing
        if isPressing { hasLongPressed = false }
    }

    mutating func longPressRecognised() -> Outcome {
        guard !hasLongPressed else { return .none }
        hasLongPressed = true
        return .longPress
    }

    mutating func tapRecognised() -> Outcome {
        hasLongPressed ? .none : .tap
    }
}

extension View {
    /// Makes a card respond to a press, a tap and, when given, a long press. VoiceOver
    /// activation runs `onTap` directly, without a gesture.
    func pressFeedback(onTap: @escaping () -> Void, onLongPress: (() -> Void)? = nil) -> some View {
        modifier(PressFeedbackModifier(onTap: onTap, onLongPress: onLongPress))
    }
}

/// The press look for a real `Button`.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PressLookModifier(isPressed: configuration.isPressed))
    }
}

private struct PressFeedbackModifier: ViewModifier {
    let onTap: () -> Void
    let onLongPress: (() -> Void)?
    @State private var press = PressInteraction()

    /// Without a long press action the gesture is only there for its pressing callback, so it must
    /// never complete.
    private var minimumDuration: TimeInterval {
        onLongPress == nil ? .infinity : AppMetrics.longPressDuration
    }

    func body(content: Content) -> some View {
        content
            .modifier(PressLookModifier(isPressed: press.isPressed))
            .onTapGesture { run(press.tapRecognised()) }
            .onLongPressGesture(minimumDuration: minimumDuration) {
                run(press.longPressRecognised())
            } onPressingChanged: { isPressing in
                press.pressingChanged(isPressing)
            }
            .accessibilityAction { onTap() }
    }

    private func run(_ outcome: PressInteraction.Outcome) {
        switch outcome {
        case .none: break
        case .tap: onTap()
        case .longPress: onLongPress?()
        }
    }
}

private struct PressLookModifier: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let look = PressLook(isPressed: isPressed, reduceMotion: reduceMotion)
        content
            .scaleEffect(look.scale)
            .opacity(look.opacity)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.7), value: look)
    }
}
