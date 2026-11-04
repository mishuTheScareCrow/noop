import XCTest
@testable import StrandAnalytics

final class TrendSummaryEngineTests: XCTestCase {
    func testWindowMeanAndSlope() {
        var m: [String: Double] = [:]
        for i in 0..<14 {
            let day = String(format: "2026-06-%02d", 1 + i)
            m[day] = Double(i) // upward trend
        }
        let r = TrendSummaryEngine.summarize(valuesByDay: m, windows: [7])
        XCTAssertEqual(r.windows.count, 1)
        let w = r.windows[0]
        XCTAssertEqual(w.windowDays, 7)
        XCTAssertGreaterThan(w.slopePerDay, 0)
        XCTAssertEqual(w.n, 7)
    }

    func testPctChangeNilWhenNoPriorWindow() {
        var m: [String: Double] = [:]
        for i in 0..<7 { m[String(format: "2026-06-%02d", 1 + i)] = 10 }
        let w = TrendSummaryEngine.windowSummary(
            sorted: m.keys.sorted().map { ($0, m[$0]!) }, windowDays: 7)!
        XCTAssertNil(w.pctChangeVsPrior)
    }

    func testForecastRequiresMinHistory() {
        var m: [String: Double] = [:]
        for i in 0..<10 { m[String(format: "2026-06-%02d", 1 + i)] = 50 + Double(i) }
        XCTAssertNil(TimeSeriesForecast.oneStep(valuesByDay: m))
    }

    func testForecastReturnsBand() {
        var m: [String: Double] = [:]
        for i in 0..<30 {
            m[String(format: "2026-05-%02d", 1 + i)] = 60 + sin(Double(i) / 3) * 5
        }
        let est = TimeSeriesForecast.oneStep(valuesByDay: m)
        XCTAssertNotNil(est)
        XCTAssertTrue(est!.isEstimate)
        XCTAssertLessThan(est!.low, est!.point)
        XCTAssertGreaterThan(est!.high, est!.point)
    }
}
