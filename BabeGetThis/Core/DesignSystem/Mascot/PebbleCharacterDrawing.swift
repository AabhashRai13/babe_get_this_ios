import SwiftUI

/// One whole pebble from the app icon: body, cream outline, feet and face.
struct PebbleCharacterDrawing {
    static let designSize = CGSize(width: 120, height: 150)
    /// The middle of the body's bottom edge: it breathes up from here and stands here.
    static let base = CGPoint(x: 60, y: 138)

    private static let bodySize = CGSize(width: 88, height: 118)
    private static let outlineWidth: CGFloat = 5
    private static let faceCenter = CGPoint(x: 60, y: 57)
    private static let faceScale: CGFloat = 1.12

    let look: PebbleLook
    let frame: PebbleFrame
    var gaze: CGVector = .zero

    func draw(in context: inout GraphicsContext, size: CGSize) {
        context.fit(Self.designSize, in: size)

        var breathing = context
        breathing.scale(around: Self.base, x: frame.breathe, y: frame.breathe)
        drawBody(in: breathing)
        drawFeet(in: context)

        breathing.translateBy(x: 0, y: frame.bob)
        drawFace(in: breathing)
    }

    private func drawBody(in context: GraphicsContext) {
        let body = CGRect(x: Self.base.x - Self.bodySize.width / 2, y: Self.base.y - Self.bodySize.height,
                          width: Self.bodySize.width, height: Self.bodySize.height)
        let outline = body.insetBy(dx: -Self.outlineWidth, dy: -Self.outlineWidth)
        context.fill(Capsule(style: .circular).path(in: outline), with: .color(AppColors.pebbleOutline))
        context.fill(Capsule(style: .circular).path(in: body),
                     with: .linearGradient(bodyGradient, startPoint: CGPoint(x: body.midX, y: body.minY),
                                           endPoint: CGPoint(x: body.midX, y: body.maxY)))
    }

    private var bodyGradient: Gradient {
        switch look.tone {
        case .slate: Gradient(colors: [AppColors.pebbleBody, AppColors.pebbleBodyDeep])
        case .mist: Gradient(colors: [AppColors.pebbleMist, AppColors.pebbleMistDeep])
        }
    }

    private func drawFeet(in context: GraphicsContext) {
        for side: CGFloat in [-1, 1] {
            let foot = CGRect(center: CGPoint(x: Self.base.x + side * 20, y: Self.base.y + 1),
                              size: CGSize(width: 30, height: 15))
            context.fill(Path(ellipseIn: foot), with: .color(AppColors.pebbleFoot))
        }
    }

    private func drawFace(in context: GraphicsContext) {
        var enlarged = context
        enlarged.scale(around: Self.faceCenter, x: Self.faceScale, y: Self.faceScale)
        let face = PebbleFace(expression: look.expression, blink: frame.blink)
        PebbleFaceDrawing(face: face, featureColor: AppColors.pebblePupil, gaze: gaze)
            .draw(in: enlarged, center: Self.faceCenter)
        if look.tone == .mist { drawLashes(on: face.eyes, in: enlarged) }
    }

    private func drawLashes(on eyes: PebbleFace.Eyes, in context: GraphicsContext) {
        for side: CGFloat in [-1, 1] {
            let eye = PebbleFaceDrawing.eyeCenter(side: side, faceCenter: Self.faceCenter)
            switch eyes {
            case .open(let openness):
                drawOpenLashes(at: eye, side: side, openness: openness, in: context)
            case .smiling:
                drawShutLashes(at: eye, side: side, arch: PebbleFaceDrawing.smilingArch,
                               angles: [22, 42, 62], in: context)
            case .closed:
                drawShutLashes(at: eye, side: side, arch: PebbleFaceDrawing.closedArch,
                               angles: [-30, -46, -62], in: context)
            }
        }
    }

    /// A lid line over the eye with three lashes at its outer end, squashed with the eye as it blinks.
    private func drawOpenLashes(at eye: CGPoint, side: CGFloat, openness: Double, in context: GraphicsContext) {
        var blinking = context
        blinking.scale(around: eye, x: side, y: openness)
        let lidRadius = PebbleFaceDrawing.eyeRadius + 0.6
        var lid = Path()
        lid.addArc(center: eye, radius: lidRadius, startAngle: .degrees(-10), endAngle: .degrees(-125), clockwise: true)
        stroke(lid, in: blinking)
        for angle in [8.0, 26, 44] {
            let direction = Self.direction(angle)
            stroke(lash(from: CGPoint(x: eye.x + direction.dx * lidRadius, y: eye.y + direction.dy * lidRadius),
                        along: direction), in: blinking)
        }
    }

    /// Three lashes along the outer end of a shut eye's line.
    private func drawShutLashes(at eye: CGPoint, side: CGFloat, arch: CGFloat, angles: [Double],
                                in context: GraphicsContext) {
        var mirrored = context
        mirrored.scale(around: eye, x: side, y: 1)
        for (along, angle) in zip([0, 0.15, 0.3], angles) {
            let root = PebbleFaceDrawing.shutEyePoint(of: eye, side: 1, arch: arch, along: along)
            stroke(lash(from: root, along: Self.direction(angle)), in: mirrored)
        }
    }

    private func lash(from root: CGPoint, along direction: CGVector) -> Path {
        let length: CGFloat = 4.5
        var path = Path()
        path.move(to: root)
        path.addLine(to: CGPoint(x: root.x + direction.dx * length, y: root.y + direction.dy * length))
        return path
    }

    private func stroke(_ path: Path, in context: GraphicsContext) {
        context.stroke(path, with: .color(AppColors.pebblePupil), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    /// Degrees above the horizontal, pointing right.
    private static func direction(_ degrees: Double) -> CGVector {
        let radians = Angle.degrees(degrees).radians
        return CGVector(dx: cos(radians), dy: -sin(radians))
    }
}
