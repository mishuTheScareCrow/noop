import Foundation
import WhoopProtocol

/// Adaptive HRmax for training-load shadow: Tanaka floor + sustained-peak updates.
///
/// Tanaka 2001: HRmax = 208 − 0.7×age. Peak updates use a NOOP operational definition
/// (30 s rolling mean HR during ≥50% HRR activity for ≥60 s), not a single published formula.
public enum AdaptiveHRMaxEstimator {

    public static let hardMaxBpm: Double = 220
    public static let tanakaMarginBpm: Double = 25
    public static let sustainedWindowSec: Int = 30
    public static let minQualifyingSec: Int = 60
    public static let qualifyingHRRFraction: Double = 0.50
    /// Upward EWMA half-life for accepted peaks (days).
    public static let peakHalfLifeDays: Double = 90

    public struct EffectiveHRMax: Equatable, Sendable {
        public let bpm: Double
        public let source: String
    }

    /// Resolve HRmax for scoring: user override wins; else max(Tanaka, smoothed observed).
    public static func effectiveHRmax(age: Double,
                                      overrideBpm: Int,
                                      state: AdaptiveHRMaxState) -> EffectiveHRMax {
        if overrideBpm > 0 {
            return EffectiveHRMax(bpm: Double(overrideBpm), source: "override")
        }
        let tanaka = StrainScorer.tanakaHRmax(age: age)
        let observed = state.smoothedObservedBpm
        if observed > tanaka + 0.5 {
            return EffectiveHRMax(bpm: max(tanaka, observed), source: "observed")
        }
        return EffectiveHRMax(bpm: tanaka, source: "tanaka")
    }

    /// Update state from one day's HR; returns new state (pure).
    public static func foldDay(state: AdaptiveHRMaxState,
                               day: String,
                               hr: [HRSample],
                               restingHR: Double,
                               tanakaBpm: Double) -> AdaptiveHRMaxState {
        guard let candidate = sustainedPeakBpm(hr: hr, restingHR: restingHR, hrMaxGuess: max(tanakaBpm, state.smoothedObservedBpm)) else {
            return state
        }
        if candidate > hardMaxBpm { return state }
        if candidate > tanakaBpm + tanakaMarginBpm {
            if state.pendingPeakBpm == nil || state.pendingPeakDay == day {
                var s = state
                s.pendingPeakBpm = candidate
                s.pendingPeakDay = day
                return s
            }
            if let pending = state.pendingPeakBpm, abs(pending - candidate) <= 3,
               state.pendingPeakDay != day {
                return acceptPeak(into: state, peak: (pending + candidate) / 2, day: day, tanakaBpm: tanakaBpm)
            }
            var s = state
            s.pendingPeakBpm = candidate
            s.pendingPeakDay = day
            return s
        }
        if candidate > state.smoothedObservedBpm + 0.5 && candidate <= tanakaBpm + tanakaMarginBpm {
            return acceptPeak(into: state, peak: candidate, day: day, tanakaBpm: tanakaBpm)
        }
        return state
    }

    private static func acceptPeak(into state: AdaptiveHRMaxState,
                                   peak: Double,
                                   day: String,
                                   tanakaBpm: Double) -> AdaptiveHRMaxState {
        let floor = tanakaBpm
        let target = max(floor, peak)
        let alpha = 1 - exp(-log(2) / peakHalfLifeDays)
        let prev = max(state.smoothedObservedBpm, floor)
        let next = prev + alpha * (target - prev)
        var s = state
        s.smoothedObservedBpm = next
        s.pendingPeakBpm = nil
        s.pendingPeakDay = nil
        s.lastUpdatedDay = day
        s.nUpdates = state.nUpdates + 1
        return s
    }

    /// Max 30 s rolling-mean HR during contiguous ≥50% HRR segments totaling ≥60 s.
    static func sustainedPeakBpm(hr: [HRSample], restingHR: Double, hrMaxGuess: Double) -> Double? {
        let sorted = hr.sorted { $0.ts < $1.ts }
        guard sorted.count >= 2, hrMaxGuess > restingHR else { return nil }
        let reserve = hrMaxGuess - restingHR
        let threshold = restingHR + qualifyingHRRFraction * reserve

        var best: Double = 0
        var runStart: Int?
        var runSamples: [HRSample] = []

        func flushRun() {
            guard let start = runStart, !runSamples.isEmpty else { return }
            let endTs = runSamples.last!.ts
            if endTs - start >= minQualifyingSec {
                if let peak = rollingMeanPeak(runSamples, windowSec: sustainedWindowSec) {
                    best = max(best, peak)
                }
            }
            runStart = nil
            runSamples = []
        }

        for s in sorted {
            if Double(s.bpm) >= threshold {
                if runStart == nil { runStart = s.ts }
                runSamples.append(s)
            } else {
                flushRun()
            }
        }
        flushRun()
        return best > 0 ? best : nil
    }

    static func rollingMeanPeak(_ samples: [HRSample], windowSec: Int) -> Double? {
        guard !samples.isEmpty else { return nil }
        var best = 0.0
        var j = 0
        for i in 0..<samples.count {
            while j < i && samples[i].ts - samples[j].ts > windowSec { j += 1 }
            let slice = samples[j...i]
            let mean = Double(slice.reduce(0) { $0 + $1.bpm }) / Double(slice.count)
            best = max(best, mean)
        }
        return best
    }
}
