import Foundation
import WhoopProtocol

// DaytimeStressFlag — Baevsky Stress Index on still, low-motion windows vs personal high band.
//
// Baevsky & Berseneva stress index from R-R histogram shape; gated by SignalQualityWindow still epochs.
// Autonomic load pattern only — not a diagnosis.

public enum DaytimeStressFlag {

    public static let ALGO_VERSION = 1
    public static let minQuality = 0.5
    public static let minStillMinutes = 10
    public static let percentileThreshold = 0.90
    public static let baselineMinScores = 7

    public struct DayScore: Equatable, Sendable {
        public let stressIndex: Double
        public let quality: Double
        public let minutesScored: Int
    }

    public struct Result: Equatable, Sendable {
        public let active: Bool
        public let stressIndex: Double?
        public let quality: Double
        public let percentileRank: Double?

        public init(active: Bool, stressIndex: Double?, quality: Double, percentileRank: Double?) {
            self.active = active; self.stressIndex = stressIndex
            self.quality = quality; self.percentileRank = percentileRank
        }
    }

    public static func scoreDay(rr: [RRInterval],
                                qualityWindows: [SignalQualityWindow],
                                maxMinutes: Int = 120) -> DayScore? {
        let still = qualityWindows.filter { $0.isStillForPpgMetrics(minQuality: minQuality) }
        guard !still.isEmpty else { return nil }
        var allRR: [Double] = []
        var minutes = 0
        for w in still {
            let endTs = w.windowStartTs + w.epochSec
            let durMin = (endTs - w.windowStartTs) / 60
            guard durMin > 0 else { continue }
            if minutes + durMin > maxMinutes { break }
            minutes += durMin
            let beats = rr.filter { $0.ts >= w.windowStartTs && $0.ts <= endTs }.map { Double($0.rrMs) }
            allRR.append(contentsOf: beats)
        }
        guard minutes >= minStillMinutes else { return nil }
        guard let si = StressIndex.stressIndex(rawRR: allRR) else { return nil }
        let q = still.map(\.quality).reduce(0, +) / Double(still.count)
        return DayScore(stressIndex: si, quality: q, minutesScored: minutes)
    }

    public static func evaluate(today: DayScore?, trailingSI: [Double]) -> Result {
        guard let today else {
            return Result(active: false, stressIndex: nil, quality: 0, percentileRank: nil)
        }
        let hist = trailingSI.sorted()
        guard hist.count >= baselineMinScores else {
            return Result(active: false, stressIndex: today.stressIndex,
                          quality: today.quality * 0.5, percentileRank: nil)
        }
        let rank = Double(hist.filter { $0 <= today.stressIndex }.count) / Double(hist.count)
        let active = rank >= percentileThreshold
        let quality = min(1, today.quality * min(1, Double(hist.count) / 14.0))
        return Result(active: active, stressIndex: today.stressIndex, quality: quality, percentileRank: rank)
    }
}
