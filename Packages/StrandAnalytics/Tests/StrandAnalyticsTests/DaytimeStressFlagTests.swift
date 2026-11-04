import XCTest
@testable import StrandAnalytics

final class DaytimeStressFlagTests: XCTestCase {

    func testNarrowHistogramLowStressNoFlag() {
        let rr = (0..<80).map { _ in 900.0 + Double.random(in: -10...10) }
        guard let si = StressIndex.stressIndex(rawRR: rr) else { return XCTFail("si nil") }
        let trailing = (0..<10).map { _ in si * 1.2 }
        let r = DaytimeStressFlag.evaluate(
            today: .init(stressIndex: si, quality: 0.8, minutesScored: 20),
            trailingSI: trailing)
        XCTAssertFalse(r.active)
    }
}
