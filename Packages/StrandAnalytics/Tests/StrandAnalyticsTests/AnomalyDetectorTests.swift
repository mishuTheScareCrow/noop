import XCTest
@testable import StrandAnalytics

final class AnomalyDetectorTests: XCTestCase {

    func testNormalHistoryCusumStaysBelowH() {
        var history: [AnomalyDetectorEngine.NightZ] = []
        for _ in 0..<30 {
            history.append(.init(restingHR: Double.random(in: -0.5...0.5),
                                 rmssd: Double.random(in: -0.5...0.5),
                                 skinTemp: Double.random(in: -0.5...0.5),
                                 respiration: Double.random(in: -0.5...0.5)))
        }
        let today = AnomalyDetectorEngine.NightZ(restingHR: 0.2, rmssd: 0.1, skinTemp: -0.1, respiration: 0.0)
        let r = AnomalyDetectorEngine.evaluate(today: today, history: history, priorCusum: 0,
                                               context: .init(baselineTrusted: true))
        XCTAssertLessThan(r.cusumValue, AnomalyDetectorEngine.cusumH)
        XCTAssertFalse(r.active)
    }

    func testInjectedDriftCanFire() {
        var history: [AnomalyDetectorEngine.NightZ] = []
        for _ in 0..<25 {
            history.append(.init(restingHR: 0, rmssd: 0, skinTemp: 0, respiration: 0))
        }
        var cusum = 0.0
        var lastFeatures = IllnessDistance.FeatureVector(restingHR: 2.5, rmssd: 2.2, skinTemp: 2.0, respiration: 1.8)
        var fired = false
        for i in 0..<5 {
            lastFeatures = IllnessDistance.FeatureVector(
                restingHR: 2.5 + Double(i) * 0.2, rmssd: 2.2, skinTemp: 2.0, respiration: 1.8)
            let z = AnomalyDetectorEngine.NightZ(
                restingHR: lastFeatures.restingHR, rmssd: lastFeatures.rmssd,
                skinTemp: lastFeatures.skinTemp, respiration: lastFeatures.respiration)
            let r = AnomalyDetectorEngine.evaluate(today: z, history: history, priorCusum: cusum,
                                                   context: .init(baselineTrusted: true))
            cusum = r.cusumValue
            history.append(z)
            if r.active { fired = true }
        }
        XCTAssertTrue(fired)
        XCTAssertGreaterThanOrEqual(AnomalyDetectorEngine.contributors(from: lastFeatures).count, 2)
    }

    private func zVector() -> IllnessDistance.FeatureVector {
        IllnessDistance.FeatureVector(restingHR: 2.5, rmssd: 2.2, skinTemp: 2.0, respiration: 1.8)
    }

    func testConfounderSuppressesActive() {
        let history = (0..<20).map { _ in
            AnomalyDetectorEngine.NightZ(restingHR: 0, rmssd: 0, skinTemp: 0, respiration: 0)
        }
        let today = AnomalyDetectorEngine.NightZ(restingHR: 3, rmssd: 3, skinTemp: 3, respiration: 3)
        let r = AnomalyDetectorEngine.evaluate(today: today, history: history, priorCusum: 10,
                                               context: .init(alcohol: true, baselineTrusted: true))
        XCTAssertFalse(r.active)
        XCTAssertTrue(r.suppressedByConfounders)
    }
}
