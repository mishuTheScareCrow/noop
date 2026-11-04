import XCTest
@testable import StrandAnalytics

final class CycleCoverlineTests: XCTestCase {

    func testFlatSeriesNoShift() {
        let nights = (0..<15).map { i in
            CycleCoverlineEngine.NightTemp(day: "2025-01-\(String(format: "%02d", i + 1))", tempC: 0.1)
        }
        let r = CycleCoverlineEngine.evaluate(nights: nights)
        XCTAssertFalse(r.shiftDetected)
    }

    func testThreeNightStepDetectsShift() {
        var nights: [CycleCoverlineEngine.NightTemp] = (0..<12).map { i in
            CycleCoverlineEngine.NightTemp(day: "d\(i)", tempC: 0.0)
        }
        nights.append(CycleCoverlineEngine.NightTemp(day: "d12", tempC: 0.6))
        nights.append(CycleCoverlineEngine.NightTemp(day: "d13", tempC: 0.65))
        nights.append(CycleCoverlineEngine.NightTemp(day: "d14", tempC: 0.7))
        let r = CycleCoverlineEngine.evaluate(nights: nights)
        XCTAssertTrue(r.shiftDetected)
        XCTAssertNotNil(r.coverlineC)
    }
}
