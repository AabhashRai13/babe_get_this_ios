import SwiftUI

// Decorative recording and transcribing animations (Android PebbleListeningIndicator.kt and
// TranscribingWaveform.kt). Both are pure drawing driven by elapsed time, hidden from
// VoiceOver, and hold still under Reduce Motion.

/// Compose's `CubicBezierEasing`: x(t) is solved for the fraction, y(t) is the eased value.
struct CubicBezierEasing: Sendable {
    let x1: Double, y1: Double, x2: Double, y2: Double

    /// `FastOutSlowInEasing`.
    static let fastOutSlowIn = CubicBezierEasing(x1: 0.4, y1: 0, x2: 0.2, y2: 1)
    /// `LinearOutSlowInEasing`.
    static let linearOutSlowIn = CubicBezierEasing(x1: 0, y1: 0, x2: 0.2, y2: 1)

    func callAsFunction(_ fraction: Double) -> Double {
        let x = min(max(fraction, 0), 1)
        if x == 0 || x == 1 { return x }
        // Bisection on x(t): monotonic for control points in [0, 1], and exact enough to draw.
        var low = 0.0, high = 1.0, t = x
        for _ in 0..<24 {
            let value = Self.bezier(t, x1, x2)
            if abs(value - x) < 1e-5 { break }
            if value < x { low = t } else { high = t }
            t = (low + high) / 2
        }
        return Self.bezier(t, y1, y2)
    }

    private static func bezier(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
    }
}

/// Compose `infiniteRepeatable` timing, as a function of seconds since the animation started.
enum RepeatingTween {
    /// `RepeatMode.Restart` with a start delay: 0 until `delay`, then 0→1 every `duration`.
    static func restart(_ elapsed: Double, duration: Double, delay: Double = 0,
                        easing: (Double) -> Double = { $0 }) -> Double {
        guard elapsed >= delay else { return 0 }
        return easing((elapsed - delay).truncatingRemainder(dividingBy: duration) / duration)
    }

    /// `RepeatMode.Reverse`: 0→1 over `duration`, then back, forever. `offset` is a
    /// fast-forward start offset (`StartOffsetType.FastForward`).
    static func reverse(_ elapsed: Double, duration: Double, offset: Double = 0,
                        easing: (Double) -> Double = { $0 }) -> Double {
        let phase = (elapsed + offset).truncatingRemainder(dividingBy: 2 * duration) / duration
        return phase <= 1 ? easing(phase) : easing(2 - phase)
    }
}

// MARK: - Recording: the pebble mascot

/// Blinking mascot face inside the recorder circle, breathing scale, pulsing sound rings and
/// floating hearts. Drawn in a 240×240 design space scaled to fit; the circle is 107 wide and
/// the rest is headroom for the rings and hearts.
struct PebbleListeningIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Canvas { context, size in
                // Reduce Motion: the first frame, which is the calm resting pose (no rings or
                // hearts yet, eyes open).
                let elapsed = reduceMotion ? 0 : max(0, timeline.date.timeIntervalSince(startedAt))
                PebbleDrawing(frame: .init(elapsed: elapsed)).draw(in: &context, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Every animated value at one instant, matching the Android transition specs.
struct PebbleFrame: Equatable {
    var rings: [Double]
    var hearts: [Double]
    var breathe: Double
    var bob: Double
    var blink: Double

    init(elapsed t: Double) {
        let ease = CubicBezierEasing.linearOutSlowIn
        rings = [0, 0.8, 1.6].map { RepeatingTween.restart(t, duration: 2.4, delay: $0, easing: ease.callAsFunction) }
        hearts = [0, 1.6].map { RepeatingTween.restart(t, duration: 3.2, delay: $0) }
        breathe = 1 + 0.06 * RepeatingTween.reverse(t, duration: 1.2, easing: ease.callAsFunction)
        bob = 2 - 5 * RepeatingTween.reverse(t, duration: 1.1, easing: ease.callAsFunction)
        // Eyes open for most of a 3.4 s cycle, then a quick squash.
        let ms = t.truncatingRemainder(dividingBy: 3.4) * 1000
        blink = switch ms {
        case ..<3094: 1
        case ..<3196: 1 - 0.88 * (ms - 3094) / 102
        default: 0.12 + 0.88 * (ms - 3196) / 204
        }
    }
}

private struct PebbleDrawing {
    private static let designSize = CGSize(width: 240, height: 240)

    let frame: PebbleFrame

    private let center = CGPoint(x: 120, y: 120)
    private let radius: CGFloat = 107 / 2
    private let leftHeart = FloatingPebbleHeart(
        start: CGPoint(x: 83, y: 52.1), rise: 78, width: 18, color: AppColors.pebbleSlate)
    private let rightHeart = FloatingPebbleHeart(
        start: CGPoint(x: 154.5, y: 57.85), rise: 78, width: 13, color: AppColors.pebbleBlush)

    func draw(in context: inout GraphicsContext, size: CGSize) {
        context.fit(Self.designSize, in: size)

        // Pulsing rings, fading out as they expand.
        for ring in frame.rings where ring > 0 && ring < 1 {
            let r = radius * (1 + 1.05 * ring)
            context.stroke(Path(circleAt: center, radius: r),
                           with: .color(AppColors.pebbleSlate.opacity(0.4 * (1 - ring))), lineWidth: 2)
        }

        leftHeart.draw(in: context, progress: frame.hearts[0])
        rightHeart.draw(in: context, progress: frame.hearts[1])

        // The circle breathes gently while listening, and the face bobs with it.
        var body = context
        body.scale(around: center, x: frame.breathe, y: frame.breathe)
        body.fill(Path(circleAt: center, radius: radius), with: .color(AppColors.pebbleSlate))
        body.translateBy(x: 0, y: frame.bob)
        PebbleFaceDrawing(face: PebbleFace(expression: .happy, blink: frame.blink), featureColor: AppColors.pebbleCream)
            .draw(in: body, center: center)
    }
}

// MARK: - Transcribing: the 5-bar waveform

/// Looping equaliser bars while the audio is transcribed. Not a live level: recording has
/// stopped and the backend reports no progress, so this only says "working on it". Each bar
/// pulses on a reversing loop with a per-bar offset, so they ripple rather than move together.
struct TranscribingWaveform: View {
    static let barCount = 5
    /// Height fractions held under Reduce Motion: a still, recognisable waveform.
    static let restingFractions: [Double] = [0.5, 0.8, 1, 0.8, 0.5]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()

    /// Bar `index`'s height fraction `elapsed` seconds in: 0.3→1 over 600 ms, reversing,
    /// each bar fast-forwarded 120 ms past the previous one.
    static func fraction(bar index: Int, elapsed: Double) -> Double {
        0.3 + 0.7 * RepeatingTween.reverse(elapsed, duration: 0.6, offset: Double(index) * 0.12,
                                           easing: CubicBezierEasing.fastOutSlowIn.callAsFunction)
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startedAt)
            HStack(alignment: .center, spacing: 6) {
                ForEach(0..<Self.barCount, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(AppColors.primary)
                        .frame(width: 6, height: 40 * (reduceMotion
                            ? Self.restingFractions[index]
                            : Self.fraction(bar: index, elapsed: elapsed)))
                }
            }
            .frame(height: 40)
        }
        .accessibilityHidden(true)
    }
}
