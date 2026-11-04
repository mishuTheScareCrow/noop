import XCTest
@testable import StrandAnalytics
import WhoopProtocol

final class ActivityPedometerTests: XCTestCase {

    func testSyntheticWalkingPeaks() {
        let fs = 25.0
        let mag = ActivityPedometer.syntheticMagnitudeSeries(freqHz: 1.8, durationS: 60, fs: fs)
        guard let r = ActivityPedometer.detectPeaks(magnitudes: mag, fs: fs, durationS: 60) else {
            return XCTFail("expected peaks")
        }
        XCTAssertGreaterThan(r.stepCount, 90)
        XCTAssertLessThan(r.stepCount, 130)
        guard let cad = r.cadenceSpm else { return XCTFail("cadence") }
        XCTAssertEqual(cad, 108, accuracy: 12)
    }

    func testSyntheticRunningPeaks() {
        let fs = 25.0
        let mag = ActivityPedometer.syntheticMagnitudeSeries(freqHz: 3.0, durationS: 60, fs: fs)
        guard let r = ActivityPedometer.detectPeaks(magnitudes: mag, fs: fs, durationS: 60) else {
            return XCTFail("expected peaks")
        }
        XCTAssertGreaterThan(r.stepCount, 150)
        guard let cad = r.cadenceSpm else { return XCTFail("cadence") }
        XCTAssertEqual(cad, 180, accuracy: 15)
    }

    func testEmptyGravityWithheld() {
        let out = ActivityPedometer.estimateDay(.init(
            gravity: [], stepSamples: [], motionIntensity: nil,
            motionEstimateSteps: nil, motionEstimateQuality: 0, ticksPerStep: 1))
        XCTAssertEqual(out.method, .withheld)
        XCTAssertNil(out.steps)
    }

    func testSparseGravityFallsBackToCounter() {
        var steps: [StepSample] = []
        for i in 0..<20 {
            steps.append(StepSample(ts: i * 120, counter: i * 50, activityClass: 1))
        }
        let grav = [GravitySample(ts: 0, x: 0, y: 0, z: 1, unit: "g"),
                    GravitySample(ts: 3600, x: 0, y: 0, z: 1, unit: "g")]
        let out = ActivityPedometer.estimateDay(.init(
            gravity: grav, stepSamples: steps, motionIntensity: nil,
            motionEstimateSteps: nil, motionEstimateQuality: 0, ticksPerStep: 1))
        XCTAssertEqual(out.method, .fallbackCounter)
        XCTAssertNotNil(out.steps)
    }

    func testWrapAwareCounter() {
        let samples = [
            StepSample(ts: 1, counter: 1000),
            StepSample(ts: 2, counter: 1100),
            StepSample(ts: 3, counter: 1200),
        ]
        XCTAssertEqual(ActivityPedometer.sumWrapAwareCounter(samples, ticksPerStep: 1), 200)
    }
}

final class EnergyEstimatorTests: XCTestCase {

    func testWithheldWithoutProfileComplete() {
        let p = UserProfile(weightKg: 70, heightCm: 170, age: 30, sex: "male")
        let st = UserProfileCompleteness.status(profile: p, bodyMetricsSaved: false)
        let day = EnergyEstimator.estimateDay(hr: [HRSample(ts: 1, bpm: 120)], profile: p,
                                              hrmax: 190, restingHR: 60, completeness: st,
                                              bodyFatPct: nil, boutWindows: [])
        XCTAssertEqual(day.method, .withheld)
        XCTAssertNil(day.activeKcal)
    }

    func testMifflinBMRWhenComplete() {
        let p = UserProfile(weightKg: 80, heightCm: 180, age: 30, sex: "male")
        let st = UserProfileCompleteness.status(profile: p, bodyMetricsSaved: true)
        let bmr = EnergyEstimator.dailyBMR(profile: p, bodyFatPct: nil, completeness: st)!
        XCTAssertGreaterThan(bmr, 1700)
        XCTAssertLessThan(bmr, 2100)
    }
}

final class Vo2maxEstimatorTests: XCTestCase {

    func testUthBaseline() {
        let v = Vo2maxEstimator.uthBaseline(hrMax: 190, restingHR: 60)!
        XCTAssertEqual(v, 15.3 * (190.0 / 60.0), accuracy: 0.01)
    }

    func testGpsRegressionIgnoredWhenWeak() {
        let base = 50.0
        let pts = (0..<5).map { Vo2maxEstimator.SpeedHrPoint(speedMps: Double($0), hr: 120) }
        XCTAssertNil(Vo2maxEstimator.gpsAdjustedVO2(baseline: base, points: pts))
    }
}

final class ActivityChangePointTests: XCTestCase {

    func testDetectsElevatedSegment() {
        var hr: [HRSample] = []
        for t in 0..<600 { hr.append(HRSample(ts: t, bpm: 65)) }
        for t in 600..<1200 { hr.append(HRSample(ts: t, bpm: 140)) }
        var grav: [GravitySample] = []
        for t in stride(from: 0, to: 1200, by: 10) {
            grav.append(GravitySample(ts: t, x: Double(t % 3) * 0.1, y: 0, z: 1, unit: "g"))
        }
        let segs = ActivityChangePointDetector.detect(hr: hr, gravity: grav, steps: [],
                                                      restingHR: 60)
        XCTAssertFalse(segs.isEmpty)
    }
}
