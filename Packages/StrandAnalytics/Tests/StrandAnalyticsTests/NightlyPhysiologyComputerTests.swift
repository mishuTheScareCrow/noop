import XCTest
import WhoopProtocol
@testable import StrandAnalytics

final class NightlyPhysiologyComputerTests: XCTestCase {

    private let t0 = 1_700_000_000

    private func stillQualityWindows(from: Int, to: Int) -> [SignalQualityWindow] {
        var out: [SignalQualityWindow] = []
        var w = signalQualityWindowStart(ts: from, epochSec: 30)
        while w < to {
            out.append(SignalQualityWindow(
                windowStartTs: w, quality: 0.9, artifactRatio: 0.05, coverage: 0.95,
                motionState: .still, nRrInput: 20, nRrArtifact: 1
            ))
            w += 30
        }
        return out
    }

    private func poorQualityWindows(from: Int, to: Int) -> [SignalQualityWindow] {
        var out: [SignalQualityWindow] = []
        var w = signalQualityWindowStart(ts: from, epochSec: 30)
        while w < to {
            out.append(SignalQualityWindow(
                windowStartTs: w, quality: 0.2, artifactRatio: 0.5, coverage: 0.3,
                motionState: .moving, nRrInput: 5, nRrArtifact: 3
            ))
            w += 30
        }
        return out
    }

    func testRestingHrMinOfCleanBins() {
        let start = t0
        let end = t0 + 3600
        var hr: [HRSample] = []
        for i in 0..<3600 {
            let bpm = (i / 300) == 2 ? 48 : 60
            hr.append(HRSample(ts: start + i, bpm: bpm))
        }
        let rr = (0..<3000).map { RRInterval(ts: start + $0, rrMs: 800) }
        let input = NightlyPhysiologyInput(
            day: "2023-11-15",
            nightStartTs: start,
            nightEndTs: end,
            hr: hr,
            rr: rr,
            qualityWindows: stillQualityWindows(from: start, to: end)
        )
        let result = NightlyPhysiologyComputer.compute(input)
        XCTAssertEqual(result.restingHrMethod, .minRolling5m)
        XCTAssertEqual(result.restingHrBpm, 48)
        XCTAssertFalse(result.suppressed.contains(.restingHr))
    }

    func testMetricsSuppressedWhenQualityLow() {
        let start = t0
        let end = t0 + 3600
        let hr = (0..<3600).map { HRSample(ts: start + $0, bpm: 60) }
        let rr = (0..<3000).map { RRInterval(ts: start + $0, rrMs: 800) }
        let input = NightlyPhysiologyInput(
            day: "2023-11-15",
            nightStartTs: start,
            nightEndTs: end,
            hr: hr,
            rr: rr,
            qualityWindows: poorQualityWindows(from: start, to: end)
        )
        let result = NightlyPhysiologyComputer.compute(input)
        XCTAssertEqual(result.nCleanBins, 0)
        XCTAssertTrue(result.suppressed.contains(.restingHr))
        XCTAssertTrue(result.suppressed.contains(.hrv))
        XCTAssertTrue(result.suppressed.contains(.resp))
        XCTAssertNil(result.lnRmssd)
        XCTAssertNil(result.restingHrBpm)
    }

    func testQualityGate_selectsBinsWithFullEpochCoverage() {
        let start = t0
        let end = start + 600
        let hr = (0..<600).map { HRSample(ts: start + $0, bpm: 55) }
        let bins = NightlyQualityGate.cleanBins(
            nightStart: start, nightEnd: end, hr: hr,
            qualityWindows: stillQualityWindows(from: start, to: end)
        )
        XCTAssertGreaterThanOrEqual(bins.count, 2)
    }
}
