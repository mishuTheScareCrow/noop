import Foundation

// SignalQualityScorer.swift — combine coverage, R-R artifact ratio, and motion into [0, 1].

public enum SignalQualityScorer {

    public static let ALGO_VERSION = 1

    public static func clamp01(_ x: Double) -> Double {
        min(1, max(0, x))
    }

    /// Expected HR samples at 1 Hz over `epochSec` seconds.
    public static func expectedHrSamples(epochSec: Int) -> Double {
        Double(max(epochSec, 1))
    }

    /// HR coverage: unique seconds with HR in window / expected seconds.
    public static func hrCoverage(hrTimestamps: [Int], windowStart: Int, windowEnd: Int, epochSec: Int) -> Double {
        let expected = expectedHrSamples(epochSec: epochSec)
        let unique = Set(hrTimestamps.filter { $0 >= windowStart && $0 < windowEnd })
        return clamp01(Double(unique.count) / expected)
    }

    /// R-R density vs nominal 60 bpm (≈1 beat/s) blended with HR coverage.
    public static func rrCoverage(rrTimestamps: [Int], windowStart: Int, windowEnd: Int, epochSec: Int) -> Double {
        let beats = rrTimestamps.filter { $0 >= windowStart && $0 < windowEnd }.count
        let expectedBeats = Double(epochSec) // ~1 Hz strap R-R when armed
        return clamp01(Double(beats) / max(expectedBeats, 1))
    }

    public static func combinedCoverage(hrTimestamps: [Int],
                                        rrTimestamps: [Int],
                                        windowStart: Int,
                                        windowEnd: Int,
                                        epochSec: Int) -> Double {
        let hr = hrCoverage(hrTimestamps: hrTimestamps, windowStart: windowStart, windowEnd: windowEnd, epochSec: epochSec)
        let rr = rrCoverage(rrTimestamps: rrTimestamps, windowStart: windowStart, windowEnd: windowEnd, epochSec: epochSec)
        if rrTimestamps.isEmpty { return hr }
        return clamp01(0.5 * hr + 0.5 * rr)
    }

    /// Motion still fraction used in quality score (0 when unknown/moving).
    public static func motionQualityFactor(_ state: MotionState, stillFraction: Double) -> Double {
        switch state {
        case .still: return clamp01(stillFraction)
        case .moving: return 0
        case .unknown: return 0.5
        }
    }

    public static func qualityScore(coverage: Double,
                                    artifactRatio: Double,
                                    motionState: MotionState,
                                    stillFraction: Double,
                                    config: SignalQualityConfig) -> Double {
        let wSum = config.coverageWeight + config.artifactWeight + config.motionWeight
        guard wSum > 0 else { return 0 }
        let wc = config.coverageWeight / wSum
        let wa = config.artifactWeight / wSum
        let wm = config.motionWeight / wSum
        let mot = motionQualityFactor(motionState, stillFraction: stillFraction)
        let raw = wc * coverage + wa * (1 - clamp01(artifactRatio)) + wm * mot
        return clamp01(raw)
    }
}
