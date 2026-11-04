import XCTest
@testable import StrandAnalytics

final class SleepBreathingPatternFlagTests: XCTestCase {

    func testStableSleepNoFlag() {
        let stable = (0..<40).map { _ in 4.0 + Double.random(in: -0.05...0.05) }
        let r = SleepBreathingPatternFlag.evaluate(.init(respIntervalsSec: stable, motionFraction: 0.05, quality: 0.8))
        XCTAssertFalse(r.patternFlag)
    }

    func testMotionPlusErraticRespFlags() {
        var intervals: [Double] = []
        for i in 0..<40 {
            intervals.append(i.isMultiple(of: 2) ? 2.5 : 6.5)
        }
        let r = SleepBreathingPatternFlag.evaluate(.init(respIntervalsSec: intervals, motionFraction: 0.4, quality: 0.75))
        XCTAssertTrue(r.patternFlag)
    }
}
