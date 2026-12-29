import SwiftUI

struct HeartParticle: Equatable {
    /// -1...1 across the width.
    let x: Double
    /// 0...1 of the travel.
    let rise: Double
    let scale: Double
    let opacity: Double
    let isBlush: Bool
}

/// Where every heart of a burst is at a given instant.
enum HeartBurstTimeline {
    static let count = 9
    /// Seconds for one heart.
    static let duration = 1.4
    /// Seconds between hearts.
    static let stagger = 0.04
    static let totalDuration = duration + stagger * Double(count - 1)

    /// Hand-placed, in order of take-off: neighbours in time start far apart, the colours alternate
    /// across the width as well as in time, and the uneven reaches keep the hearts out of a band.
    private static let flights: [(lane: Int, reach: Double)] = [
        (0, 1), (5, 0.7), (8, 0.85), (3, 0.95), (6, 0.75), (1, 0.8), (4, 0.9), (7, 1), (2, 0.72),
    ]

    static func particles(at elapsed: Double) -> [HeartParticle] {
        (0..<count).compactMap { particle($0, at: elapsed) }
    }

    private static func particle(_ index: Int, at elapsed: Double) -> HeartParticle? {
        let progress = (elapsed - stagger * Double(index)) / duration
        guard progress > 0, progress < 1 else { return nil }
        let flight = flights[index]
        return HeartParticle(x: Double(flight.lane) / Double(count - 1) * 2 - 1,
                             rise: slowingDown(progress) * flight.reach,
                             scale: FloatingPebbleHeart.scale(at: progress),
                             opacity: FloatingPebbleHeart.opacity(at: progress),
                             isBlush: index.isMultiple(of: 2))
    }

    private static func slowingDown(_ progress: Double) -> Double {
        1 - (1 - progress) * (1 - progress)
    }
}

/// One burst of hearts rising over the view it covers, played each time `trigger` changes.
struct HeartBurst: View {
    let trigger: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt: Date?

    var body: some View {
        flight
            .padding(.top, -HeartField.headroom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: trigger) { startedAt = Self.flightStart(at: .now, reduceMotion: reduceMotion) }
            .task(id: startedAt) { await land() }
    }

    static func flightStart(at now: Date, reduceMotion: Bool) -> Date? {
        reduceMotion ? nil : now
    }

    @ViewBuilder
    private var flight: some View {
        if let startedAt {
            TimelineView(.animation) { timeline in
                HeartField(hearts: HeartBurstTimeline.particles(at: timeline.date.timeIntervalSince(startedAt)))
            }
        } else {
            Color.clear
        }
    }

    /// Takes the timeline away once the last heart has faded, so nothing animates while idle.
    private func land() async {
        guard let takeOff = startedAt else { return }
        let remaining = HeartBurstTimeline.totalDuration - Date.now.timeIntervalSince(takeOff)
        try? await Task.sleep(for: .seconds(remaining))
        if !Task.isCancelled { startedAt = nil }
    }
}

/// Hearts at one instant. They set off from the middle of the content below the headroom.
struct HeartField: View {
    /// How far above the covered view the hearts may fly.
    static let headroom: CGFloat = 96

    private static let heartWidth: CGFloat = 24

    let hearts: [HeartParticle]

    var body: some View {
        Canvas { context, size in
            for heart in hearts { draw(heart, in: context, size: size) }
        }
    }

    private func draw(_ heart: HeartParticle, in context: GraphicsContext, size: CGSize) {
        let startY = (Self.headroom + size.height) / 2
        let travel = startY - Self.heartWidth / 2
        let halfSpread = size.width / 2 - Self.heartWidth
        PebbleHeart(center: CGPoint(x: size.width / 2 + halfSpread * heart.x, y: startY - travel * heart.rise),
                    width: Self.heartWidth * heart.scale,
                    color: heart.isBlush ? AppColors.blush : AppColors.pebbleBody,
                    opacity: heart.opacity)
            .draw(in: context)
    }
}
