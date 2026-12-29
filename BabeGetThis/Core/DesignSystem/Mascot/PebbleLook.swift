enum PebbleExpression: CaseIterable, Sendable { case happy, joyful, sleepy, worried }

enum PebbleTone: CaseIterable, Sendable { case slate, mist }

struct PebbleLook: Equatable, Sendable {
    var tone: PebbleTone = .slate
    var expression: PebbleExpression = .happy
}

struct PebbleFace: Equatable {
    enum Eyes: Equatable { case open(Double), smiling, closed }

    let eyes: Eyes
    /// In degrees; positive lifts the inner ends.
    let browTilt: Double
    /// 1 is a full smile, -1 a frown.
    let smile: Double

    init(expression: PebbleExpression, blink: Double) {
        switch expression {
        case .happy: (eyes, browTilt, smile) = (.open(blink), 0, 1)
        case .joyful: (eyes, browTilt, smile) = (.smiling, 0, 1)
        case .sleepy: (eyes, browTilt, smile) = (.closed, 0, 0.4)
        case .worried: (eyes, browTilt, smile) = (.open(blink), 14, -0.5)
        }
    }
}
