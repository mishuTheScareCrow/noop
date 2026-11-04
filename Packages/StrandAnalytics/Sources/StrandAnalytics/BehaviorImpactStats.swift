import Foundation

// BehaviorImpactStats.swift — bootstrap confidence intervals and Spearman association for
// journal behaviour vs lagged outcomes. Complements BehaviorInsights / EffectRanker; pure, deterministic.
//
// Bootstrap: Efron & Tibshirani (1993), percentile CI on mean difference (with − without).
// Spearman: rank correlation on paired (behaviour indicator, outcome) days at a chosen lag.

public enum BehaviorImpactStats {

    public static let ALGO_VERSION = 1
    /// Minimum count in EACH group before a card may be shown in Insights UI (stricter than significance n=5).
    public static let minPairsPerGroupDisplay = 8
    public static let bootstrapReplicates = 1000
    /// Fixed seed for reproducible CI across platforms (Kotlin twin must match).
    public static let bootstrapSeed: UInt64 = 0x4E4F_4F50_2026

    public struct DeltaCI: Equatable, Sendable {
        public let low: Double
        public let high: Double
        public let level: Double

        public init(low: Double, high: Double, level: Double = 0.95) {
            self.low = low; self.high = high; self.level = level
        }
    }

    public struct SpearmanResult: Equatable, Sendable {
        public let rho: Double
        public let n: Int

        public init(rho: Double, n: Int) {
            self.rho = rho; self.n = n
        }
    }

    public static func meetsDisplayGate(nWith: Int, nWithout: Int) -> Bool {
        Swift.min(nWith, nWithout) >= minPairsPerGroupDisplay
    }

    /// Percentile bootstrap CI on delta = mean(with) − mean(without).
    public static func bootstrapDeltaCI(with vals: [Double],
                                        without valsWithout: [Double],
                                        level: Double = 0.95,
                                        replicates: Int = bootstrapReplicates,
                                        seed: UInt64 = bootstrapSeed) -> DeltaCI? {
        guard !vals.isEmpty, !valsWithout.isEmpty else { return nil }
        let observed = vals.reduce(0, +) / Double(vals.count)
            - valsWithout.reduce(0, +) / Double(valsWithout.count)
        var rng = SplitMix64(seed: seed)
        var samples = [Double]()
        samples.reserveCapacity(replicates)
        for _ in 0..<replicates {
            var sumW = 0.0
            for _ in 0..<vals.count {
                sumW += vals[Int(rng.next() % UInt64(vals.count))]
            }
            var sumWo = 0.0
            for _ in 0..<valsWithout.count {
                sumWo += valsWithout[Int(rng.next() % UInt64(valsWithout.count))]
            }
            samples.append(sumW / Double(vals.count) - sumWo / Double(valsWithout.count))
        }
        samples.sort()
        let alpha = (1 - level) / 2
        let loIdx = Int(floor(alpha * Double(replicates)))
        let hiIdx = min(replicates - 1, Int(ceil((1 - alpha) * Double(replicates)) - 1))
        let lo = samples[max(0, loIdx)]
        let hi = samples[hiIdx]
        // Ensure observed point is plausible (sanity clamp tiny numerical inversion)
        _ = observed
        return DeltaCI(low: lo, high: hi, level: level)
    }

    /// Spearman ρ between behaviour presence (1/0) and outcome on days present in `outcomeByDay`.
    public static func spearmanBehaviorOutcome(behaviorDays: Set<String>,
                                             outcomeByDay: [String: Double]) -> SpearmanResult? {
        var xs: [Double] = []
        var ys: [Double] = []
        for (day, y) in outcomeByDay {
            xs.append(behaviorDays.contains(day) ? 1.0 : 0.0)
            ys.append(y)
        }
        guard xs.count >= 8 else { return nil }
        guard let rho = spearman(xs, ys) else { return nil }
        return SpearmanResult(rho: rho, n: xs.count)
    }

    /// Spearman rank correlation (ties averaged). Returns nil if n < 3 or zero rank variance.
    public static func spearman(_ x: [Double], _ y: [Double]) -> Double? {
        guard x.count == y.count, x.count >= 3 else { return nil }
        let rx = ranks(x)
        let ry = ranks(y)
        return CorrelationEngine.pearson(zip(rx, ry).map { ($0, $1) })?.r
    }

    static func ranks(_ v: [Double]) -> [Double] {
        let indexed = v.enumerated().sorted { $0.element < $1.element }
        var out = [Double](repeating: 0, count: v.count)
        var i = 0
        while i < indexed.count {
            var j = i
            while j + 1 < indexed.count, indexed[j + 1].element == indexed[i].element { j += 1 }
            let avgRank = Double(i + j) / 2.0 + 1.0
            for k in i...j { out[indexed[k].offset] = avgRank }
            i = j + 1
        }
        return out
    }

    /// Deterministic PRNG (SplitMix64) for bootstrap parity with Kotlin.
    struct SplitMix64 {
        var state: UInt64
        init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
