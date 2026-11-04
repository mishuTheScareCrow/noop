import Foundation
import WhoopProtocol

// IrregularPulseScreening — sample entropy + Shannon entropy of NN intervals on still, high-quality windows.
//
// Sample entropy (Richman & Moorman, 2000): m=2, r=0.2×SD of the series.
// Shannon entropy of binned NN intervals supplements dispersion. Combined score vs personal baseline.
// Screening only — never names arrhythmia or AFib.

public enum IrregularPulseScreening {

    public static let ALGO_VERSION = 1
    public static let minWindowSec = 300
    public static let minBeats = 60
    public static let minAggregateQuality = 0.7
    public static let minQualityForWindow = 0.5
    public static let baselineWindowNights = 14
    public static let scoreZThreshold = 2.0

    public struct WindowScore: Equatable, Sendable {
        public let score: Double
        public let quality: Double
        public let beatCount: Int
    }

    public struct Result: Equatable, Sendable {
        public let active: Bool
        public let score: Double?
        public let quality: Double
        public let baselineScore: Double?

        public init(active: Bool, score: Double?, quality: Double, baselineScore: Double?) {
            self.active = active; self.score = score; self.quality = quality
            self.baselineScore = baselineScore
        }
    }

    /// Sample entropy for RR series in milliseconds (m=2, r=0.2 SD).
    public static func sampleEntropy(rawRR: [Double], m: Int = 2, rFactor: Double = 0.2) -> Double? {
        let clean = HRVAnalyzer.cleanRR(rawRR)
        guard clean.count > m + 2 else { return nil }
        let sd = stdDev(clean)
        guard sd > 0 else { return nil }
        let r = rFactor * sd
        let n = clean.count
        func countMatches(_ mLen: Int) -> (Int, Int) {
            var a = 0, b = 0
            for i in 0..<(n - mLen) {
                let template = Array(clean[i..<(i + mLen)])
                for j in (i + 1)..<(n - mLen) {
                    let other = Array(clean[j..<(j + mLen)])
                    let d = zip(template, other).map { abs($0 - $1) }.max() ?? 0
                    if d <= r {
                        if mLen == m { a += 1 } else { b += 1 }
                    }
                }
            }
            return (a, b)
        }
        let (a, b) = countMatches(m)
        let (a1, b1) = countMatches(m + 1)
        guard a > 0, b > 0, a1 > 0, b1 > 0 else { return nil }
        return -log((Double(b1) / Double(b)) / (Double(a1) / Double(a)))
    }

    public static func shannonEntropyBins(rawRR: [Double], binMs: Double = 50) -> Double? {
        let clean = HRVAnalyzer.cleanRR(rawRR)
        guard clean.count >= minBeats else { return nil }
        let minV = clean.min()!, maxV = clean.max()!
        let span = max(maxV - minV, binMs)
        let bins = max(1, Int(ceil(span / binMs)))
        var counts = [Int](repeating: 0, count: bins)
        for v in clean {
            let idx = min(bins - 1, Int((v - minV) / binMs))
            counts[idx] += 1
        }
        let n = Double(clean.count)
        var h = 0.0
        for c in counts where c > 0 {
            let p = Double(c) / n
            h -= p * log(p)
        }
        return h
    }

    /// Combined irregularity score (higher = more irregular). Uses entropy terms + CV of RR.
    public static func irregularityScore(rawRR: [Double]) -> Double? {
        guard let samp = sampleEntropy(rawRR: rawRR),
              let shannon = shannonEntropyBins(rawRR: rawRR) else { return nil }
        let clean = HRVAnalyzer.cleanRR(rawRR)
        guard clean.count >= minBeats else { return nil }
        let mean = clean.reduce(0, +) / Double(clean.count)
        guard mean > 0 else { return nil }
        let cv = stdDev(clean) / mean
        return samp + shannon * 0.1 + cv * 10
    }

    public static func scoreStillWindows(rr: [RRInterval],
                                         qualityWindows: [SignalQualityWindow],
                                         minQuality: Double = minQualityForWindow) -> WindowScore? {
        guard !rr.isEmpty, !qualityWindows.isEmpty else { return nil }
        let still = qualityWindows.filter { $0.isStillForPpgMetrics(minQuality: minQuality) }
        guard !still.isEmpty else { return nil }
        var selected: [Double] = []
        var qSum = 0.0
        var qN = 0
        for w in still {
            let endTs = w.windowStartTs + w.epochSec
            let dur = endTs - w.windowStartTs
            guard dur >= minWindowSec else { continue }
            let beats = rr.filter { $0.ts >= w.windowStartTs && $0.ts <= endTs }.map { Double($0.rrMs) }
            guard beats.count >= minBeats / 2 else { continue }
            selected.append(contentsOf: beats)
            qSum += w.quality; qN += 1
        }
        guard selected.count >= minBeats else { return nil }
        guard let score = irregularityScore(rawRR: selected) else { return nil }
        let quality = qN > 0 ? qSum / Double(qN) : 0
        return WindowScore(score: score, quality: quality, beatCount: selected.count)
    }

    public static func evaluate(today: WindowScore?,
                                trailingScores: [Double]) -> Result {
        guard let today else {
            return Result(active: false, score: nil, quality: 0, baselineScore: nil)
        }
        guard today.quality >= minAggregateQuality else {
            return Result(active: false, score: today.score, quality: today.quality, baselineScore: nil)
        }
        let base = trailingScores
        guard base.count >= 5 else {
            return Result(active: false, score: today.score, quality: today.quality * 0.5, baselineScore: nil)
        }
        let mean = base.reduce(0, +) / Double(base.count)
        let sd = max(stdDev(base), 1e-6)
        let z = (today.score - mean) / sd
        let active = z >= scoreZThreshold
        let quality = min(1, today.quality * min(1, Double(base.count) / Double(baselineWindowNights)))
        return Result(active: active, score: today.score, quality: quality, baselineScore: mean)
    }

    static func stdDev(_ xs: [Double]) -> Double {
        guard xs.count > 1 else { return 0 }
        let m = xs.reduce(0, +) / Double(xs.count)
        let v = xs.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(xs.count - 1)
        return sqrt(max(0, v))
    }
}
