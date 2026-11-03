import Foundation
import WhoopProtocol

// StreamIntegrity.swift — normalize timestamped BLE batches: sort, dedupe, out-of-order, gap flags.
//
// Uses integer unix seconds only (no Calendar / local TZ) so window alignment stays stable across DST.

public enum StreamIntegrity {

    public static let ALGO_VERSION = 1

    public static let defaultGapMultiplier: Double = 3.0
    /// Minimum gap (seconds) before flagging a BLE dropout regardless of median spacing.
    public static let defaultMinGapSec: Int = 5
    public static let defaultMaxGapLookbackSec: Double = 300

    public struct NormalizedSeries<T: Equatable>: Equatable {
        public let samples: [T]
        public let flags: [StreamSampleFlags]
    }

    // MARK: - Timestamp-only normalization

    /// Sort, dedupe identical `ts`, mark out-of-order arrivals and gaps vs median positive spacing.
    public static func normalizeTimestamps(_ timestamps: [Int],
                                           gapMultiplier: Double = defaultGapMultiplier,
                                           minGapSec: Int = defaultMinGapSec) -> NormalizedSeries<Int> {
        guard !timestamps.isEmpty else { return NormalizedSeries(samples: [], flags: []) }
        let indexed = timestamps.enumerated().map { (i: $0.offset, ts: $0.element) }
        let sorted = indexed.sorted { a, b in
            if a.ts != b.ts { return a.ts < b.ts }
            return a.i < b.i
        }
        var outTs: [Int] = []
        var flags: [StreamSampleFlags] = []
        var seenTs = Set<Int>()
        var lastAcceptedTs: Int?
        let medianGap = medianPositiveGap(sorted.map(\.ts))

        for item in sorted {
            if seenTs.contains(item.ts) {
                flags.append(StreamSampleFlags(isDuplicate: true))
                continue
            }
            seenTs.insert(item.ts)
            var f = StreamSampleFlags()
            if let prev = lastAcceptedTs {
                if item.ts < prev { f = StreamSampleFlags(isOutOfOrder: true) }
                let gap = Double(item.ts - prev)
                let threshold = max(Double(minGapSec), gapMultiplier * medianGap)
                if gap > threshold {
                    f = StreamSampleFlags(isOutOfOrder: f.isOutOfOrder, hasGapBefore: true)
                }
            }
            outTs.append(item.ts)
            flags.append(f)
            lastAcceptedTs = item.ts
        }
        return NormalizedSeries(samples: outTs, flags: flags)
    }

    public static func normalizeHRSamples(_ hr: [HRSample],
                                          gapMultiplier: Double = defaultGapMultiplier,
                                          minGapSec: Int = defaultMinGapSec) -> NormalizedSeries<HRSample> {
        let sorted = hr.sorted { a, b in
            if a.ts != b.ts { return a.ts < b.ts }
            return a.bpm < b.bpm
        }
        return normalizeSamples(sorted, ts: { $0.ts }, gapMultiplier: gapMultiplier, minGapSec: minGapSec)
    }

    public static func normalizeGravitySamples(_ grav: [GravitySample],
                                               gapMultiplier: Double = defaultGapMultiplier,
                                               minGapSec: Int = defaultMinGapSec) -> NormalizedSeries<GravitySample> {
        let sorted = grav.sorted { a, b in
            if a.ts != b.ts { return a.ts < b.ts }
            if a.x != b.x { return a.x < b.x }
            if a.y != b.y { return a.y < b.y }
            return a.z < b.z
        }
        return normalizeSamples(sorted, ts: { $0.ts }, gapMultiplier: gapMultiplier, minGapSec: minGapSec)
    }

    public static func normalizeRRIntervals(_ rr: [RRInterval],
                                            gapMultiplier: Double = defaultGapMultiplier,
                                            minGapSec: Int = defaultMinGapSec) -> NormalizedSeries<RRInterval> {
        let sorted = rr.sorted { a, b in
            if a.ts != b.ts { return a.ts < b.ts }
            return a.rrMs < b.rrMs
        }
        var out: [RRInterval] = []
        var flags: [StreamSampleFlags] = []
        var seen = Set<String>()
        var lastTs: Int?
        let medianGap = medianPositiveGap(sorted.map(\.ts))
        for sample in sorted {
            let key = "\(sample.ts)-\(sample.rrMs)"
            if seen.contains(key) {
                flags.append(StreamSampleFlags(isDuplicate: true))
                continue
            }
            seen.insert(key)
            let t = sample.ts
            var f = StreamSampleFlags()
            if let prevTs = lastTs {
                if t < prevTs { f = StreamSampleFlags(isOutOfOrder: true) }
                let gap = Double(t - prevTs)
                let threshold = max(Double(minGapSec), gapMultiplier * medianGap)
                if gap > threshold {
                    f = StreamSampleFlags(isOutOfOrder: f.isOutOfOrder, hasGapBefore: true)
                }
            }
            out.append(sample)
            flags.append(f)
            lastTs = t
        }
        return NormalizedSeries(samples: out, flags: flags)
    }

    // MARK: - Helpers

    private static func normalizeSamples<T: Equatable>(
        _ sorted: [T],
        ts: (T) -> Int,
        gapMultiplier: Double,
        minGapSec: Int
    ) -> NormalizedSeries<T> {
        guard !sorted.isEmpty else { return NormalizedSeries(samples: [], flags: []) }
        var out: [T] = []
        var flags: [StreamSampleFlags] = []
        var seenTs = Set<Int>()
        var lastTs: Int?
        let medianGap = medianPositiveGap(sorted.map(ts))

        for sample in sorted {
            let t = ts(sample)
            if seenTs.contains(t) {
                flags.append(StreamSampleFlags(isDuplicate: true))
                continue
            }
            seenTs.insert(t)
            var f = StreamSampleFlags()
            if let prevTs = lastTs {
                if t < prevTs { f = StreamSampleFlags(isOutOfOrder: true) }
                let gap = Double(t - prevTs)
                let threshold = max(Double(minGapSec), gapMultiplier * medianGap)
                if gap > threshold {
                    f = StreamSampleFlags(isOutOfOrder: f.isOutOfOrder, hasGapBefore: true)
                }
            }
            out.append(sample)
            flags.append(f)
            lastTs = t
        }
        return NormalizedSeries(samples: out, flags: flags)
    }

    /// Median spacing between consecutive timestamps, restricted to (0, maxGapLookbackSec).
    public static func medianPositiveGap(_ times: [Int],
                                         maxGapLookbackSec: Double = defaultMaxGapLookbackSec) -> Double {
        guard times.count >= 2 else { return 1.0 }
        let sorted = times.sorted()
        var gaps: [Double] = []
        for i in 0..<(sorted.count - 1) {
            let g = Double(sorted[i + 1] - sorted[i])
            if g > 0 && g < maxGapLookbackSec { gaps.append(g) }
        }
        guard !gaps.isEmpty else { return 1.0 }
        gaps.sort()
        return max(gaps[gaps.count / 2], 1.0)
    }
}
