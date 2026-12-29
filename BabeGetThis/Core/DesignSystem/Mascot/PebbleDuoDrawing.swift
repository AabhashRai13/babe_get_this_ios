import SwiftUI

/// The app icon's picture: slate behind on the left, mist in front on the right, a heart between
/// their heads, and the shopping list they hold together.
struct PebbleDuoDrawing {
    static let designSize = CGSize(width: 240, height: 240)

    let slateFrame: PebbleFrame
    let mistFrame: PebbleFrame

    private let slate = Stance(base: CGPoint(x: 78, y: 174), scale: 1.22, tilt: .zero)
    private let mist = Stance(base: CGPoint(x: 179, y: 176), scale: 1.04, tilt: .degrees(-7))
    private let card = CGRect(x: 60, y: 126, width: 116, height: 110)

    func draw(in context: inout GraphicsContext, size: CGSize) {
        context.fit(Self.designSize, in: size)
        drawHeart(in: context)
        drawPebble(.slate, at: slate, frame: slateFrame, gaze: CGVector(dx: 0.36, dy: 0.32), in: context)
        drawPebble(.mist, at: mist, frame: mistFrame, gaze: CGVector(dx: -0.2, dy: 0.42), in: context)
        drawCard(in: context)
        drawArm(at: CGPoint(x: 55, y: 131), size: CGSize(width: 27, height: 42), tilt: .degrees(-28),
                color: AppColors.pebbleBody, in: context)
        drawArm(at: CGPoint(x: 180, y: 145), size: CGSize(width: 21, height: 32), tilt: .degrees(22),
                color: AppColors.pebbleMistDeep, in: context)
    }

    private struct Stance {
        let base: CGPoint
        let scale: CGFloat
        let tilt: Angle
    }

    private func drawPebble(_ tone: PebbleTone, at stance: Stance, frame: PebbleFrame, gaze: CGVector,
                            in context: GraphicsContext) {
        var standing = context
        standing.translateBy(x: stance.base.x, y: stance.base.y)
        standing.rotate(by: stance.tilt)
        standing.scaleBy(x: stance.scale, y: stance.scale)
        standing.translateBy(x: -PebbleCharacterDrawing.base.x, y: -PebbleCharacterDrawing.base.y)
        PebbleCharacterDrawing(look: PebbleLook(tone: tone), frame: frame, gaze: gaze)
            .draw(in: &standing, size: PebbleCharacterDrawing.designSize)
    }

    /// The mist glow keeps the cream heart visible on a cream screen.
    private func drawHeart(in context: GraphicsContext) {
        let center = CGPoint(x: 160, y: 28)
        var tilted = context
        tilted.rotate(around: center, by: .degrees(20))
        tilted.addFilter(.shadow(color: AppColors.pebbleMistDeep, radius: 1.5))
        PebbleHeart(center: center, width: 30, color: AppColors.pebbleOutline).draw(in: tilted)
    }

    private func drawCard(in context: GraphicsContext) {
        let paper = RoundedRectangle(cornerRadius: 10, style: .continuous).path(in: card)
        context.fill(paper, with: .color(AppColors.pebbleOutline))
        context.stroke(paper, with: .color(AppColors.pebbleMist.opacity(0.6)), lineWidth: 2)
        drawClip(in: context)
        drawTick(in: context)
        for row in 0..<3 {
            let y = card.minY + 42 + CGFloat(row) * 24
            if row > 0 { drawEmptyCircle(at: CGPoint(x: card.minX + 35, y: y), in: context) }
            drawLine(from: CGPoint(x: card.minX + 71, y: y), in: context)
        }
    }

    private func drawClip(in context: GraphicsContext) {
        let clip = RoundedRectangle(cornerRadius: 5, style: .continuous)
            .path(in: CGRect(center: CGPoint(x: card.midX, y: card.minY + 2), size: CGSize(width: 35, height: 14)))
        context.fill(clip, with: .color(AppColors.pebbleOutline))
        context.fill(clip, with: .color(AppColors.pebbleMist.opacity(0.6)))
    }

    private func drawTick(in context: GraphicsContext) {
        var tick = Path()
        tick.move(to: CGPoint(x: card.minX + 24, y: card.minY + 41))
        tick.addLine(to: CGPoint(x: card.minX + 32.5, y: card.minY + 49))
        tick.addLine(to: CGPoint(x: card.minX + 50, y: card.minY + 30))
        context.stroke(tick, with: .color(AppColors.tertiary),
                       style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
    }

    private func drawEmptyCircle(at center: CGPoint, in context: GraphicsContext) {
        context.stroke(Path(circleAt: center, radius: 5.5), with: .color(AppColors.pebbleMist), lineWidth: 2.8)
    }

    private func drawLine(from start: CGPoint, in context: GraphicsContext) {
        var line = Path()
        line.move(to: start)
        line.addLine(to: CGPoint(x: start.x + 24, y: start.y))
        context.stroke(line, with: .color(AppColors.pebbleMist), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
    }

    private func drawArm(at center: CGPoint, size: CGSize, tilt: Angle, color: Color, in context: GraphicsContext) {
        var tilted = context
        tilted.rotate(around: center, by: tilt)
        tilted.fill(Path(ellipseIn: CGRect(center: center, size: size)), with: .color(color))
    }
}
