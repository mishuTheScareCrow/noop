import XCTest
import WhoopProtocol
@testable import StrandAnalytics

final class SignalQualityPipelineTests: XCTestCase {

    func testMotionGating_stillVsMoving() {
        let base = 1_700_000_000
        var still: [GravitySample] = []
        for i in 0..<10 {
            still.append(GravitySample(ts: base + i, x: 0, y: 0, z: 1.0))
        }
        let epochs = MotionGating.epochMotionStates(gravity: still, rangeStart: base, rangeEnd: base + 30)
        XCTAssertEqual(epochs.first?.motionState, .still)

        var moving = still
        moving[5] = GravitySample(ts: base + 5, x: 0.4, y: 0, z: 1.0)
        let epochsMove = MotionGating.epochMotionStates(gravity: moving, rangeStart: base, rangeEnd: base + 30)
        XCTAssertEqual(epochsMove.first?.motionState, .moving)
    }

    func testQualityScore_dropsWithArtifacts() {
        let cfg = SignalQualityConfig()
        let clean = SignalQualityScorer.qualityScore(
            coverage: 0.9, artifactRatio: 0.05, motionState: .still, stillFraction: 1.0, config: cfg)
        let dirty = SignalQualityScorer.qualityScore(
            coverage: 0.9, artifactRatio: 0.6, motionState: .still, stillFraction: 1.0, config: cfg)
        XCTAssertGreaterThan(clean, dirty)
    }

    func testPpgMaskHelper() {
        let w = SignalQualityWindow(windowStartTs: 0, quality: 0.8, artifactRatio: 0.1,
                                    coverage: 0.9, motionState: .still, nRrInput: 10, nRrArtifact: 1)
        XCTAssertTrue(w.isStillForPpgMetrics())
        let bad = SignalQualityWindow(windowStartTs: 0, quality: 0.8, artifactRatio: 0.1,
                                      coverage: 0.9, motionState: .moving, nRrInput: 10, nRrArtifact: 1)
        XCTAssertFalse(bad.isStillForPpgMetrics())
    }

    func testPipeline_emitsWindows() {
        let t0 = 1_700_000_000
        let hr = (0..<30).map { HRSample(ts: t0 + $0, bpm: 60) }
        let rr = (0..<25).map { RRInterval(ts: t0 + $0, rrMs: 800) }
        let grav = (0..<10).map { GravitySample(ts: t0 + $0 * 3, x: 0, y: 0, z: 1) }
        let wins = SignalQualityPipeline.computeWindows(rr: rr, hr: hr, gravity: grav,
                                                        rangeStart: t0, rangeEnd: t0 + 30)
        XCTAssertEqual(wins.count, 1)
        XCTAssertGreaterThan(wins[0].quality, 0)
    }
}
