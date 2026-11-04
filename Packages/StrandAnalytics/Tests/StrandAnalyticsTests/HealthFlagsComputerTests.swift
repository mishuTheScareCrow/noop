import XCTest
@testable import StrandAnalytics

final class HealthFlagsComputerTests: XCTestCase {

    func testAllTogglesOffYieldsEmptyFlags() {
        let input = HealthFlagsComputer.DayInputs(day: "2025-01-01")
        let r = HealthFlagsComputer.compute(input, prefs: .init())
        XCTAssertTrue(r.flags.isEmpty)
    }

    func testAnomalyToggleRunsEngine() {
        let input = HealthFlagsComputer.DayInputs(
            day: "2025-01-15",
            anomalyToday: .init(restingHR: 3, rmssd: 2.5, skinTemp: 2, respiration: 2),
            anomalyHistory: (0..<20).map { _ in .init(restingHR: 0, rmssd: 0, skinTemp: 0, respiration: 0) },
            anomalyContext: .init(baselineTrusted: true))
        let r = HealthFlagsComputer.compute(input, prefs: .init(anomaly: true))
        XCTAssertEqual(r.flags.count, 1)
        XCTAssertEqual(r.flags[0].kind, .anomaly)
    }
}
