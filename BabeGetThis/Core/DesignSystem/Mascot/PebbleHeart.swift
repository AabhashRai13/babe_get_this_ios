import SwiftUI

/// The one heart shape the pebbles share. `center` is the middle of its box, `width` the box's width.
struct PebbleHeart {
    var center: CGPoint
    var width: CGFloat
    var color: Color
    var opacity: Double = 1

    func draw(in context: GraphicsContext) {
        context.fill(path, with: .color(color.opacity(opacity)))
    }

    /// Drawn in a 40×36 box.
    private var path: Path {
        let unit = width / 40
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: center.x + (x - 20) * unit, y: center.y + (y - 18) * unit)
        }
        var path = Path()
        path.move(to: p(20, 34))
        path.addCurve(to: p(2, 10.5), control1: p(7, 24), control2: p(2, 17))
        path.addCurve(to: p(10.5, 2), control1: p(2, 5), control2: p(6, 2))
        path.addCurve(to: p(20, 8), control1: p(14.5, 2), control2: p(18, 4.5))
        path.addCurve(to: p(29.5, 2), control1: p(22, 4.5), control2: p(25.5, 2))
        path.addCurve(to: p(38, 10.5), control1: p(34, 2), control2: p(38, 5))
        path.addCurve(to: p(20, 34), control1: p(38, 17), control2: p(33, 24))
        path.closeSubpath()
        return path
    }
}

/// A heart that floats up from `start`, fading in then out while it grows from 0.5× to 1.05×.
struct FloatingPebbleHeart {
    let start: CGPoint
    let rise: CGFloat
    let width: CGFloat
    let color: Color

    func draw(in context: GraphicsContext, progress: Double) {
        guard progress > 0, progress < 1 else { return }
        PebbleHeart(center: CGPoint(x: start.x, y: start.y - rise * progress),
                    width: width * Self.scale(at: progress),
                    color: color,
                    opacity: Self.opacity(at: progress))
            .draw(in: context)
    }

    static func scale(at progress: Double) -> Double {
        0.5 + 0.55 * progress
    }

    static func opacity(at progress: Double) -> Double {
        progress < 0.18 ? progress / 0.18 * 0.95 : 0.95 * (1 - (progress - 0.18) / 0.82)
    }
}
