import Foundation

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
