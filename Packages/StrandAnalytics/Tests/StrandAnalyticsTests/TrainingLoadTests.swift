import XCTest
@testable import StrandAnalytics
import WhoopProtocol

final class TrainingLoadTests: XCTestCase {

    private func hr(_ bpm: Int, _ n: Int, start: Int = 0) -> [HRSample] {
        (0..<n).map { HRSample(ts: start + $0, bpm: bpm) }
    }

    func testComputeDetailZoneMinutesSum() {
        guard let d = StrainScorer.computeDetail(hr(155, 600), maxHR: 190, restingHR: 60) else {
            return XCTFail("expected detail")
        }
        let zoneSum = d.zoneMinutes.reduce(0, +)
        XCTAssertEqual(zoneSum, 10, accuracy: 0.2)
        XCTAssertEqual(d.strain21, d.strain100 * StrainScorer.strain21Scale, accuracy: 0.02)
    }

    func testRestNearZeroTRIMP() {
        guard let d = StrainScorer.computeDetail(hr(62, 600), maxHR: 190, restingHR: 60) else {
            return XCTFail("expected detail")
        }
        XCTAssertLessThan(d.trimp, 5)
    }

    func testSteadyRunMonotonicWithDuration() {
        let short = StrainScorer.computeDetail(hr(170, 600), maxHR: 190, restingHR: 60)!
        let long = StrainScorer.computeDetail(hr(170, 1200), maxHR: 190, restingHR: 60)!
        XCTAssertGreaterThan(long.trimp, short.trimp)
        XCTAssertGreaterThan(long.strain100, short.strain100)
    }

    func testIntervalsBeatSteadyMean() {
        var samples: [HRSample] = []
        for i in 0..<600 {
            let bpm = (i / 60) % 2 == 0 ? 175 : 130
            samples.append(HRSample(ts: i, bpm: bpm))
        }
        let intervals = StrainScorer.computeDetail(samples, maxHR: 190, restingHR: 60)!
        let steady = StrainScorer.computeDetail(hr(152, 600), maxHR: 190, restingHR: 60)!
        XCTAssertGreaterThan(intervals.trimp, steady.trimp)
    }

    func testBanisterFitnessFatigueEWMA() {
        let days = (0..<21).map { ("2026-01-\(String(format: "%02d", $0 + 1))", Double($0 + 1) * 10) }
        let (series, _) = BanisterFitnessFatigue.reduce(days: days)
        XCTAssertEqual(series.count, 21)
        XCTAssertGreaterThan(series.last!.ctl, series.first!.ctl)
    }

    func testAdaptiveHRMaxTanakaFloor() {
        let eff = AdaptiveHRMaxEstimator.effectiveHRmax(age: 30, overrideBpm: 0, state: AdaptiveHRMaxState())
        XCTAssertEqual(eff.bpm, StrainScorer.tanakaHRmax(age: 30), accuracy: 0.1)
        XCTAssertEqual(eff.source, "tanaka")
    }

    func testPostExerciseHRR() {
        var samples: [HRSample] = []
        for t in 0..<300 { samples.append(HRSample(ts: t, bpm: 170)) }
        for t in 300..<420 { samples.append(HRSample(ts: t, bpm: 170 - (t - 300) / 3)) }
        let hrr = PostExerciseHRR.measure(boutStart: 0, boutEnd: 299, hr: samples)
        XCTAssertNotNil(hrr.hrr1Bpm)
        XCTAssertGreaterThan(hrr.hrr1Bpm!, 0)
    }

    func testEffortDriversOmitsMissingHRR() {
        let b = EffortLoadBreakdown(
            hrMaxUsed: 187, hrMaxSource: "tanaka", trimpMethod: "edwards",
            trimp: 50, strain100: 44, strain21: 9.2, zoneMinutes: [8, 1, 0.5, 0, 0, 0],
            workouts: [], ctl: 40, atl: 45, tsb: -5, acwrEwma: 1.1,
            hrr1Median: nil, hrr2Median: nil,
            muscularLoadExperimental: nil, muscularLoadQuality: nil,
            liveStrain100: 40, deltaVsLive: 4)
        let rows = EffortDrivers.fromBreakdown(b)
        XCTAssertFalse(rows.contains { $0.label.contains("recovery") })
    }
}
