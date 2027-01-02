import XCTest
@testable import BabeGetThis

final class HeartBurstTests: XCTestCase {
    func testNothingFliesBeforeTheStartOrOnceTheBurstIsOver() {
        XCTAssertEqual(HeartBurstTimeline.particles(at: -0.1), [])
        XCTAssertEqual(HeartBurstTimeline.particles(at: HeartBurstTimeline.totalDuration), [])
    }

    func testTheLastHeartIsStillInTheAirJustBeforeTheBurstIsOver() {
        XCTAssertEqual(HeartBurstTimeline.particles(at: HeartBurstTimeline.totalDuration - 0.01).count, 1)
    }

    func testMidFlightEveryHeartIsRisingAndVisible() {
        let hearts = HeartBurstTimeline.particles(at: 0.6)
        XCTAssertEqual(hearts.count, HeartBurstTimeline.count)
        for heart in hearts {
            XCTAssertTrue((0...1).contains(heart.rise))
            XCTAssertTrue((-1...1).contains(heart.x))
            XCTAssertGreaterThan(heart.opacity, 0)
            XCTAssertLessThanOrEqual(heart.opacity, 0.95)
        }
    }

    func testLaterHeartsTrailEarlierOnesAndColoursAlternate() {
        let hearts = HeartBurstTimeline.particles(at: 0.6)
        XCTAssertGreaterThan(hearts[0].rise, hearts[8].rise)
        XCTAssertNotEqual(hearts[0].isBlush, hearts[1].isBlush)
        // Hearts 0 and 7 reach equally high, so only their take-off times can part them.
        XCTAssertGreaterThan(hearts[0].rise, hearts[7].rise)
    }

    func testHeartsTakeOffOneAfterAnother() {
        XCTAssertEqual(HeartBurstTimeline.particles(at: HeartBurstTimeline.stagger / 2).count, 1)
    }

    func testTheSameInstantAlwaysDrawsTheSameHearts() {
        XCTAssertEqual(HeartBurstTimeline.particles(at: 0.3), HeartBurstTimeline.particles(at: 0.3))
    }

    func testNoFlightStartsUnderReduceMotion() {
        let now = Date()
        XCTAssertEqual(HeartBurst.flightStart(at: now, reduceMotion: false), now)
        XCTAssertNil(HeartBurst.flightStart(at: now, reduceMotion: true))
    }
}
