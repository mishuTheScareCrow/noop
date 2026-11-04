import XCTest
@testable import StrandAnalytics
import WhoopProtocol

final class SleepWakeActigraphyTests: XCTestCase {

    func testColeKripkeParityWithSleepStager() {
        let counts = [Double](repeating: 0, count: 20)
        XCTAssertEqual(SleepWakeActigraphy.coleKripke(counts), SleepStager.coleKripke(counts))
        var high = [Double](repeating: 0, count: 9)
        high[4] = 300
        XCTAssertEqual(SleepWakeActigraphy.coleKripke(high), SleepStager.coleKripke(high))
    }

    func testRescaleCountsParity() {
        XCTAssertEqual(SleepWakeActigraphy.rescaleCounts([200]), SleepStager.rescaleCounts([200]))
    }

    func testFusionIntersectionRequiresBoth() {
        let ck = [true, true, false]
        let sd = [true, false, true]
        let fused = SleepWakeActigraphy.fuseSleepEpochs(ck: ck, sadeh: sd, rule: .intersection)
        XCTAssertEqual(fused, [true, false, false])
    }

    func testDetectSessionsOnStillNight() {
        let t0 = 1_700_000_000
        var grav: [GravitySample] = []
        for i in 0..<7200 {
            grav.append(GravitySample(ts: t0 + i, x: 0, y: 0, z: 1))
        }
        let hr = (0..<7200).map { HRSample(ts: t0 + $0, bpm: 52) }
        let res = SleepWakeActigraphy.detectSessions(
            gravity: grav, hr: hr,
            rangeStart: t0, rangeEnd: t0 + 7200,
            config: SleepWakeActigraphyConfig(applyHrConfirm: true)
        )
        XCTAssertFalse(res.sessions.isEmpty)
    }
}

final class SleepWakeMetricsTests: XCTestCase {

    func testMetricsSolWasoEfficiency() {
        let start = 0.0
        let edges = [0.0, 30, 60, 90, 120]
        let flags = [false, true, false, true]
        let m = SleepWakeActigraphy.metrics(forBout: 0, end: 120, sleepFlags: flags, edges: edges)
        XCTAssertEqual(m.tibSec, 120, accuracy: 0.1)
        XCTAssertEqual(m.tstSec, 60, accuracy: 0.1)
        XCTAssertEqual(m.solSec, 30, accuracy: 0.1)
        XCTAssertEqual(m.wasoSec, 30, accuracy: 0.1)
        XCTAssertEqual(m.efficiency, 0.5, accuracy: 0.01)
    }
}

final class SleepWakeMainNapTests: XCTestCase {

    func testMainNightLongerBlockWins() {
        let bouts = [(start: 1000, end: 4000), (start: 50_000, end: 50_900)]
        let edges = [0.0, 30]
        let flags = [true]
        let sessions = SleepWakeActigraphy.labelMainAndNaps(
            bouts, sleepFlags: flags, edges: edges, tzOffsetSeconds: 0
        )
        XCTAssertEqual(sessions.count, 2)
        XCTAssertTrue(sessions[0].isMain)
        XCTAssertTrue(sessions[1].isNap)
    }
}

final class SleepWakeShadowTests: XCTestCase {

    func testShadowProducesExportJSON() {
        let cmp = SleepWakeActigraphyShadow.run(
            day: "2024-01-02",
            gravity: [],
            hr: [],
            rangeStart: 0,
            rangeEnd: 100,
            tzOffsetSeconds: 0,
            liveSleepStarts: []
        )
        XCTAssertTrue(cmp.exportJSON.contains("algoVersion"))
    }
}
