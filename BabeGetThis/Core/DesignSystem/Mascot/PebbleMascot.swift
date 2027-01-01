import SwiftUI

/// One pebble, filling the frame it is given at 120:150. With `hearts`, hearts float up beside its head.
struct PebbleMascot: View {
    private let look: PebbleLook
    private let hearts: Bool

    init(_ look: PebbleLook = PebbleLook(), hearts: Bool = false) {
        self.look = look
        self.hearts = hearts
    }

    var body: some View {
        PebbleStage(designSize: PebbleCharacterDrawing.designSize) { context, size, elapsed in
            PebbleMascotDrawing(look: look, hearts: hearts, frame: PebbleFrame(elapsed: elapsed))
                .draw(in: &context, size: size)
        }
    }
}

/// Both pebbles holding their list, as on the app icon, filling the square they are given.
struct PebbleDuo: View {
    /// Mist lives a little slower, so the two never blink and breathe in lockstep.
    private static let mistPace = 0.86

    var body: some View {
        PebbleStage(designSize: PebbleDuoDrawing.designSize) { context, size, elapsed in
            PebbleDuoDrawing(slateFrame: PebbleFrame(elapsed: elapsed),
                             mistFrame: PebbleFrame(elapsed: elapsed * Self.mistPace))
                .draw(in: &context, size: size)
        }
    }
}

private struct PebbleMascotDrawing {
    let look: PebbleLook
    let hearts: Bool
    let frame: PebbleFrame

    private let leftHeart = FloatingPebbleHeart(
        start: CGPoint(x: 13, y: 38), rise: 28, width: 20, color: AppColors.pebbleBody)
    private let rightHeart = FloatingPebbleHeart(
        start: CGPoint(x: 108, y: 34), rise: 26, width: 17, color: AppColors.blush)

    func draw(in context: inout GraphicsContext, size: CGSize) {
        if hearts { drawHearts(in: context, size: size) }
        PebbleCharacterDrawing(look: look, frame: frame).draw(in: &context, size: size)
    }

    private func drawHearts(in context: GraphicsContext, size: CGSize) {
        var behind = context
        behind.fit(PebbleCharacterDrawing.designSize, in: size)
        leftHeart.draw(in: behind, progress: frame.hearts[0])
        rightHeart.draw(in: behind, progress: frame.hearts[1])
    }
}

/// Runs a pebble drawing's clock. Under Reduce Motion it stays at 0, the resting pose.
struct PebbleStage: View {
    static let calmFrameInterval = 1.0 / 30

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date()

    let designSize: CGSize
    /// The least time between two redraws. With none, every display frame is drawn.
    let frameInterval: Double?
    let draw: (_ context: inout GraphicsContext, _ size: CGSize, _ elapsed: Double) -> Void

    init(designSize: CGSize, frameInterval: Double? = PebbleStage.calmFrameInterval,
         draw: @escaping (inout GraphicsContext, CGSize, Double) -> Void) {
        self.designSize = designSize
        self.frameInterval = frameInterval
        self.draw = draw
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: frameInterval, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                draw(&context, size, Self.elapsed(at: timeline.date, since: startedAt, reduceMotion: reduceMotion))
            }
        }
        .aspectRatio(designSize, contentMode: .fit)
        .accessibilityHidden(true)
    }

    static func elapsed(at now: Date, since start: Date, reduceMotion: Bool) -> Double {
        reduceMotion ? 0 : max(0, now.timeIntervalSince(start))
    }
}

#Preview {
    VStack {
        PebbleDuo()
        HStack {
            ForEach(PebbleExpression.allCases, id: \.self) { expression in
                PebbleMascot(PebbleLook(expression: expression), hearts: expression == .joyful)
            }
        }
        HStack {
            ForEach(PebbleExpression.allCases, id: \.self) { expression in
                PebbleMascot(PebbleLook(tone: .mist, expression: expression))
            }
        }
    }
    .padding()
    .background(AppColors.background)
}
