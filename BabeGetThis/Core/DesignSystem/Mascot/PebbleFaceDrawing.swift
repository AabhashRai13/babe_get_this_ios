import SwiftUI

/// The face every pebble shares, on the recorder and on the characters.
struct PebbleFaceDrawing {
    static let eyeRadius: CGFloat = 10
    static let smilingArch: CGFloat = 7
    static let closedArch: CGFloat = 0

    let face: PebbleFace
    let featureColor: Color
    /// Where the pupils look, in eye radii from straight ahead.
    var gaze: CGVector = .zero

    static func eyeCenter(side: CGFloat, faceCenter: CGPoint) -> CGPoint {
        CGPoint(x: faceCenter.x + side * (5 + eyeRadius), y: faceCenter.y - 1)
    }

    /// A point on a shut eye's line: `along` runs from 0 at the outer end to 1 at the nose.
    static func shutEyePoint(of eye: CGPoint, side: CGFloat, arch: CGFloat, along t: CGFloat) -> CGPoint {
        let halfWidth = 0.8 * eyeRadius
        return CGPoint(x: eye.x + side * halfWidth * (1 - 2 * t), y: eye.y + arch * (0.5 - 4 * t * (1 - t)))
    }

    func draw(in context: GraphicsContext, center: CGPoint) {
        for side: CGFloat in [-1, 1] {
            drawBrow(side: side, in: context, center: center)
            drawEye(at: Self.eyeCenter(side: side, faceCenter: center), in: context)
            drawBlush(side: side, in: context, center: center)
        }
        drawSmile(in: context, center: center)
    }

    /// "M4 14 Q 20 2 36 12" in a 40×18 box, scaled to 22 wide; the right brow mirrors the left.
    private func drawBrow(side: CGFloat, in context: GraphicsContext, center: CGPoint) {
        let unit: CGFloat = 22 / 40
        let browCenter = CGPoint(x: center.x + side * (8 + 11), y: center.y - 23 + 9 * unit)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: browCenter.x - side * (x - 20) * unit, y: browCenter.y + (y - 9) * unit)
        }
        var path = Path()
        path.move(to: p(4, 14))
        path.addQuadCurve(to: p(36, 12), control: p(20, 2))

        var tilted = context
        tilted.rotate(around: browCenter, by: .degrees(side * face.browTilt))
        tilted.stroke(path, with: .color(featureColor), style: roundStroke(5 * unit))
    }

    private func drawEye(at eye: CGPoint, in context: GraphicsContext) {
        switch face.eyes {
        case .open(let openness): drawOpenEye(at: eye, openness: openness, in: context)
        case .smiling: drawShutEye(at: eye, arch: Self.smilingArch, in: context)
        case .closed: drawShutEye(at: eye, arch: Self.closedArch, in: context)
        }
    }

    private func drawOpenEye(at eye: CGPoint, openness: Double, in context: GraphicsContext) {
        var lid = context
        lid.scale(around: eye, x: 1, y: openness)
        lid.fill(Path(circleAt: eye, radius: Self.eyeRadius), with: .color(AppColors.pebbleEye))
        let pupilRadius = 0.48 * Self.eyeRadius
        let pupil = CGPoint(x: eye.x + gaze.dx * Self.eyeRadius, y: eye.y + (gaze.dy - 0.04) * Self.eyeRadius)
        lid.fill(Path(circleAt: pupil, radius: pupilRadius), with: .color(AppColors.pebblePupil))
        let glint = CGPoint(x: pupil.x - 0.34 * pupilRadius, y: pupil.y - 0.42 * pupilRadius)
        lid.fill(Path(circleAt: glint, radius: 0.34 * pupilRadius), with: .color(AppColors.pebbleEye))
    }

    private func drawShutEye(at eye: CGPoint, arch: CGFloat, in context: GraphicsContext) {
        var path = Path()
        path.move(to: Self.shutEyePoint(of: eye, side: -1, arch: arch, along: 0))
        path.addQuadCurve(to: Self.shutEyePoint(of: eye, side: 1, arch: arch, along: 0),
                          control: CGPoint(x: eye.x, y: eye.y - arch * 1.5))
        context.stroke(path, with: .color(featureColor), style: roundStroke(3))
    }

    /// A soft 11×7 oval overlapping the bottom of the eye.
    private func drawBlush(side: CGFloat, in context: GraphicsContext, center: CGPoint) {
        let blush = CGPoint(x: center.x + side * (17 + 5.5), y: center.y + 10)
        var cheek = context
        cheek.scale(around: blush, x: 1, y: 7 / 11)
        let gradient = Gradient(stops: [
            .init(color: AppColors.pebbleBlush.opacity(0.9), location: 0.55),
            .init(color: AppColors.pebbleBlush.opacity(0), location: 1),
        ])
        cheek.fill(Path(circleAt: blush, radius: 5.5),
                   with: .radialGradient(gradient, center: blush, startRadius: 0, endRadius: 5.5))
    }

    /// "M5 5 Q 20 18 35 5" in a 40×20 box, scaled to 20 wide.
    private func drawSmile(in context: GraphicsContext, center: CGPoint) {
        let unit: CGFloat = 20 / 40
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: center.x + (x - 20) * unit, y: center.y + 15 + y * unit)
        }
        var path = Path()
        path.move(to: p(5, 5))
        path.addQuadCurve(to: p(35, 5), control: p(20, 5 + 13 * face.smile))
        context.stroke(path, with: .color(featureColor), style: roundStroke(5 * unit))
    }

    private func roundStroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round)
    }
}
