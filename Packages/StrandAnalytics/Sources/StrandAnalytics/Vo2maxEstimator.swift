import Foundation

/// VO₂max estimate (Uth–Sørensen HRmax/HRrest ratio) with optional GPS HR–speed refinement;
/// fitness age derived via Nes 2011 normative curve on the estimated VO₂.
///
/// Uth, Sørensen et al.: VO₂max ≈ 15.3 × (HRmax / HRrest) (ml/kg/min). Informational fitness
/// estimate only — not a laboratory test.
public enum Vo2maxEstimator {

    public static let ALGO_VERSION = 1
    public static let uthFactor = 15.3
    public static let minGpsPoints = 12
    public static let minRSquared = 0.35

    public struct SpeedHrPoint: Equatable, Sendable {
        public let speedMps: Double
        public let hr: Double
        public init(speedMps: Double, hr: Double) {
            self.speedMps = speedMps; self.hr = hr
        }
    }

    public struct Result: Equatable, Sendable {
        public let vo2max: Double?
        public let source: String
        public let quality: Double
        public let fitnessAge: Double?
    }

    public static func uthBaseline(hrMax: Double, restingHR: Double) -> Double? {
        guard hrMax > restingHR, restingHR >= 35, hrMax <= 230 else { return nil }
        return uthFactor * (hrMax / restingHR)
    }

    /// Simple linear regression y = a + b x; returns (slope, intercept, rSquared).
    public static func linearRegression(_ xs: [Double], _ ys: [Double]) -> (b: Double, a: Double, r2: Double)? {
        guard xs.count == ys.count, xs.count >= 3 else { return nil }
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0, ssTot = 0.0
        for i in xs.indices {
            num += (xs[i] - mx) * (ys[i] - my)
            den += (xs[i] - mx) * (xs[i] - mx)
        }
        guard den > 0 else { return nil }
        let b = num / den
        let a = my - b * mx
        var ssRes = 0.0
        for i in xs.indices {
            let pred = a + b * xs[i]
            ssRes += (ys[i] - pred) * (ys[i] - pred)
            ssTot += (ys[i] - my) * (ys[i] - my)
        }
        let r2 = ssTot > 0 ? max(0, 1 - ssRes / ssTot) : 0
        return (b, a, r2)
    }

    public static func gpsAdjustedVO2(baseline: Double, points: [SpeedHrPoint]) -> (Double, Double)? {
        let xs = points.map(\.speedMps).filter { $0 >= 0.5 && $0 <= 15 }
        let ys = points.filter { $0.speedMps >= 0.5 && $0.speedMps <= 15 }.map(\.hr)
        guard xs.count >= minGpsPoints, xs.count == ys.count,
              let reg = linearRegression(xs, ys), reg.r2 >= minRSquared, reg.b > 0 else { return nil }
        let refSpeed = 3.0
        let hrAtRef = reg.a + reg.b * refSpeed
        guard hrAtRef > 0 else { return nil }
        let scale = min(1.15, max(0.85, 120.0 / hrAtRef))
        return (baseline * scale, reg.r2)
    }

    /// Fitness age from estimated VO₂ using Nes waist-cancellation inverse (PA at reference).
    public static func fitnessAgeFromVO2(vo2: Double, age: Double, sex: String,
                                         restingHR: Double, paIndex: Double) -> Double? {
        guard vo2 > 0 else { return nil }
        let refVO2 = FitnessAgeEngine.estimateVO2max(
            age: age, sex: sex, waistCm: 85, restingHR: FitnessAgeEngine.restingHRReference,
            paIndex: FitnessAgeEngine.paiReference)
        let slope = sex.lowercased() == "female" ? FitnessAgeEngine.womenAge : FitnessAgeEngine.menAge
        guard slope > 0 else { return nil }
        let delta = (refVO2 - vo2) / slope
        let fa = age + delta
        return min(FitnessAgeEngine.maxAge, max(FitnessAgeEngine.minAge, fa))
    }

    public static func estimate(hrMax: Double, restingHR: Double,
                                age: Double, sex: String,
                                paIndex: Double,
                                gpsPoints: [SpeedHrPoint]) -> Result {
        guard let base = uthBaseline(hrMax: hrMax, restingHR: restingHR) else {
            return Result(vo2max: nil, source: "withheld", quality: 0, fitnessAge: nil)
        }
        var vo2 = base
        var source = "uth_sorensen"
        var quality = 0.55
        if let (adj, r2) = gpsAdjustedVO2(baseline: base, points: gpsPoints) {
            vo2 = adj
            source = "uth_gps_regression"
            quality = min(0.85, 0.55 + r2 * 0.3)
        }
        let fa = fitnessAgeFromVO2(vo2: vo2, age: age, sex: sex, restingHR: restingHR, paIndex: paIndex)
        return Result(vo2max: vo2, source: source, quality: quality, fitnessAge: fa)
    }
}
