import Foundation

// AnomalyDetectorEngine — multivariate baseline deviation with rolling covariance Mahalanobis distance
// and a one-sided CUSUM on sustained drift. Builds on IllnessDistance linear algebra; adds temporal
// persistence (Page/ CUSUM family; see Basseville & Nikiforov, 1993) so single noisy nights rarely fire.
//
// Feature vector orientation matches IllnessSignalEngine: RHR ↑, RMSSD ↓ (negated z), skin temp ↑, resp ↑.
// Confounder suppression reuses IllnessSignalEngine.Context. APPROXIMATE, non-clinical.

public enum AnomalyDetectorEngine {

    public static let ALGO_VERSION = 1
    public static let historyWindow = 35
    public static let minHistoryNights = 14
    public static let distanceThreshold = 2.5
    public static let minDeviatingFeatures = 2
    public static let featureZThreshold = 2.0
    /// CUSUM slack (standard-deviation units on D).
    public static let cusumK = 0.5
    /// CUSUM decision threshold.
    public static let cusumH = 4.0

    public struct NightZ: Equatable, Sendable {
        public var restingHR: Double?
        public var rmssd: Double?
        public var skinTemp: Double?
        public var respiration: Double?
        public init(restingHR: Double? = nil, rmssd: Double? = nil,
                    skinTemp: Double? = nil, respiration: Double? = nil) {
            self.restingHR = restingHR; self.rmssd = rmssd
            self.skinTemp = skinTemp; self.respiration = respiration
        }

        func asFeatureVector() -> IllnessDistance.FeatureVector {
            IllnessDistance.FeatureVector(restingHR: restingHR, rmssd: rmssd,
                                            skinTemp: skinTemp, respiration: respiration)
        }
    }

    public struct Result: Equatable, Sendable {
        public let active: Bool
        public let mahalanobisD: Double
        public let cusumValue: Double
        public let contributors: [HealthFlagContributor]
        public let quality: Double
        public let suppressedByConfounders: Bool

        public init(active: Bool, mahalanobisD: Double, cusumValue: Double,
                    contributors: [HealthFlagContributor], quality: Double,
                    suppressedByConfounders: Bool) {
            self.active = active; self.mahalanobisD = mahalanobisD
            self.cusumValue = cusumValue; self.contributors = contributors
            self.quality = quality; self.suppressedByConfounders = suppressedByConfounders
        }
    }

    /// Rolling sample correlation over complete 4-feature nights in `history` (excludes `today`).
    public static func rollingCorrelation(history: [NightZ]) -> [[Double]]? {
        let vecs = history.compactMap { n -> [Double]? in
            guard let r = n.restingHR, let h = n.rmssd, let s = n.skinTemp, let p = n.respiration else { return nil }
            return [r, h, s, p]
        }
        guard vecs.count >= minHistoryNights else { return nil }
        let k = 4
        var mean = [Double](repeating: 0, count: k)
        for v in vecs { for i in 0..<k { mean[i] += v[i] } }
        for i in 0..<k { mean[i] /= Double(vecs.count) }
        var cov = [[Double]](repeating: [Double](repeating: 0, count: k), count: k)
        let n = Double(vecs.count)
        for v in vecs {
            for i in 0..<k {
                let di = v[i] - mean[i]
                for j in 0..<k { cov[i][j] += di * (v[j] - mean[j]) }
            }
        }
        for i in 0..<k { for j in 0..<k { cov[i][j] /= max(1, n - 1) } }
        // Normalize to correlation.
        var corr = cov
        for i in 0..<k {
            let si = sqrt(max(cov[i][i], 1e-12))
            for j in 0..<k {
                let sj = sqrt(max(cov[j][j], 1e-12))
                corr[i][j] = cov[i][j] / (si * sj)
            }
        }
        return corr
    }

    public static func contributors(from features: IllnessDistance.FeatureVector) -> [HealthFlagContributor] {
        var out: [HealthFlagContributor] = []
        if let z = features.restingHR, z >= featureZThreshold { out.append(.restingHR) }
        if let z = features.rmssd, z >= featureZThreshold { out.append(.hrv) }
        if let z = features.skinTemp, z >= featureZThreshold { out.append(.skinTemp) }
        if let z = features.respiration, z >= featureZThreshold { out.append(.respiration) }
        return out
    }

    /// Evaluate today's anomaly flag. `priorCusum` is yesterday's CUSUM state (0 on cold start).
    public static func evaluate(today: NightZ,
                                history: [NightZ],
                                priorCusum: Double,
                                context: IllnessSignalEngine.Context) -> Result {
        guard context.baselineTrusted else {
            return Result(active: false, mahalanobisD: 0, cusumValue: 0, contributors: [],
                          quality: 0, suppressedByConfounders: false)
        }
        let corr = rollingCorrelation(history: history)
        let dist = IllnessDistance.evaluate(features: today.asFeatureVector(), correlation: corr)
        let cusum = max(0, priorCusum + dist.distance - cusumK)
        let contrib = contributors(from: today.asFeatureVector())
        let instant = dist.distance > distanceThreshold && dist.deviatingFeatures >= minDeviatingFeatures
        let sustained = cusum >= cusumH
        var active = instant || sustained
        var suppressed = false
        if active && contextHasConfounder(context) {
            suppressed = true
            active = false
        }
        if context.alreadyUnwell { active = false }
        let quality: Double
        if dist.distance.isNaN || dist.distance <= 0 {
            quality = 0
        } else {
            let histCount = history.count
            let histFactor = min(1, Double(histCount) / Double(historyWindow))
            let corrFactor = corr == nil ? 0.6 : 1.0
            quality = min(1, histFactor * corrFactor * min(1, dist.distance / 4))
        }
        return Result(active: active, mahalanobisD: dist.distance, cusumValue: cusum,
                      contributors: contrib, quality: quality, suppressedByConfounders: suppressed)
    }

    static func contextHasConfounder(_ ctx: IllnessSignalEngine.Context) -> Bool {
        ctx.alcohol || ctx.stress || ctx.sauna || ctx.hardOrLateWorkout || ctx.travelPhaseJump
    }
}
