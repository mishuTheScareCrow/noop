import Foundation
import WhoopProtocol

// MotionGating.swift — gravity-delta motion states per fixed wall-clock epoch.
//
// WHOOP stores gravity vectors (g), not raw IMU. Movement proxy = L2 norm of consecutive
// sample deltas (same idea as SleepStager.gravityDeltas, separate threshold for quality gating).

public enum MotionGating {

    public static let ALGO_VERSION = 1

    /// Per-sample delta above this (g) counts as movement within an epoch.
    public static let defaultStillThresholdG: Double = 0.015

    public struct EpochMotion: Equatable, Sendable {
        public let windowStartTs: Int
        public let motionState: MotionState
        /// Fraction of gravity samples in epoch with delta ≤ still threshold.
        public let stillFraction: Double
        public let nSamples: Int
    }

    /// L2 magnitude of gravity change vs previous sample; first sample → 0.
    public static func gravityDeltas(_ grav: [GravitySample]) -> [Double] {
        guard !grav.isEmpty else { return [] }
        var deltas: [Double] = []
        deltas.reserveCapacity(grav.count)
        for i in 0..<grav.count {
            if i == 0 {
                deltas.append(0)
            } else {
                let p = grav[i - 1], c = grav[i]
                let dx = p.x - c.x, dy = p.y - c.y, dz = p.z - c.z
                deltas.append((dx * dx + dy * dy + dz * dz).squareRoot())
            }
        }
        return deltas
    }

    /// Classify each epoch in `[rangeStart, rangeEnd)` (half-open) using gravity samples.
    public static func epochMotionStates(gravity: [GravitySample],
                                         rangeStart: Int,
                                         rangeEnd: Int,
                                         epochSec: Int = SignalQualityAlgo.defaultEpochSec,
                                         stillThresholdG: Double = defaultStillThresholdG) -> [EpochMotion] {
        guard epochSec > 0, rangeEnd > rangeStart else { return [] }
        let sorted = gravity.sorted { $0.ts < $1.ts }
        let deltas = gravityDeltas(sorted)
        var out: [EpochMotion] = []
        var wStart = signalQualityWindowStart(ts: rangeStart, epochSec: epochSec)
        while wStart < rangeEnd {
            let wEnd = wStart + epochSec
            var n = 0
            var nStill = 0
            for i in 0..<sorted.count {
                let ts = sorted[i].ts
                guard ts >= wStart && ts < wEnd else { continue }
                n += 1
                if deltas[i] <= stillThresholdG { nStill += 1 }
            }
            let state: MotionState
            let stillFrac: Double
            if n == 0 {
                state = .unknown
                stillFrac = 0
            } else {
                stillFrac = Double(nStill) / Double(n)
                state = stillFrac >= 0.75 ? .still : .moving
            }
            out.append(EpochMotion(windowStartTs: wStart, motionState: state,
                                   stillFraction: stillFrac, nSamples: n))
            wStart += epochSec
        }
        return out
    }

    public static func motionState(forWindowStart wStart: Int,
                                   from epochs: [EpochMotion]) -> EpochMotion? {
        epochs.first { $0.windowStartTs == wStart }
    }
}
