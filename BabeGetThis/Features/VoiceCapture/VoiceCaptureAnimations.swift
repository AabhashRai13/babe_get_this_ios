import SwiftUI

// Decorative recording and transcribing animations (Android PebbleListeningIndicator.kt and
// TranscribingWaveform.kt). Both are pure drawing driven by elapsed time, hidden from
// VoiceOver, and hold still under Reduce Motion.

// MARK: - Recording: the pebble mascot

/// Blinking mascot face inside the recorder circle, breathing scale, pulsing sound rings and
/// floating hearts. Drawn in a 240×240 design space scaled to fit; the circle is 107 wide and
/// the rest is headroom for the rings and hearts.
struct PebbleListeningIndicator: View {
    var body: some View {
        PebbleStage(designSize: PebbleDrawing.designSize, frameInterval: nil) { context, size, elapsed in
            PebbleDrawing(frame: PebbleFrame(elapsed: elapsed)).draw(in: &context, size: size)
        }
    }
}

private struct PebbleDrawing {
    static let designSize = CGSize(width: 240, height: 240)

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
