import Foundation

// RRArtifactCorrector.swift — Lipponen & Tarvainen (2019) R-R artifact detection and correction.
//
// Method: Lipponen, J. A., & Tarvainen, M. P. (2019). A robust algorithm for heart rate variability
// time series artefact correction using novel beat classification. Journal of Medical Engineering
// & Technology, 43(3), 173–181. Ported from the Kubios / NeuroKit2 RR-level rules (adaptive QD
// thresholds on dRR and mRR subspaces, Figure 1 decision tree).

public enum RRArtifactCorrector {

    public static let ALGO_VERSION = 1

    public static let rrMinMs: Double = 300
    public static let rrMaxMs: Double = 2000

    public static let c1: Double = 0.13
    public static let c2: Double = 0.17
    public static let alpha: Double = 5.2
    public static let windowWidth: Int = 91
    public static let medfiltOrder: Int = 11

    public struct Detection: Equatable, Sendable {
        public let ectopic: [Int]
        public let missed: [Int]
        public let extra: [Int]
        public let longShort: [Int]

        public var allArtifactIndices: Set<Int> {
            Set(ectopic + missed + extra + longShort)
        }
    }

    public struct Result: Equatable, Sendable {
        /// Corrected R-R intervals (ms), possibly shorter/longer than input after merge/split.
        public let correctedRR: [Double]
        /// Label per **input** beat (same count as original series passed to `correct`).
        public let inputLabels: [RRBeatLabel]
        public let nInput: Int
        public let nArtifact: Int
        public var artifactRatio: Double {
            guard nInput > 0 else { return 0 }
            return Double(nArtifact) / Double(nInput)
        }
    }

    /// Detect artifact beat indices using the LT2019 decision tree (expects in-range RR ms).
    public static func detect(_ rrMs: [Double],
                              c1: Double = RRArtifactCorrector.c1,
                              c2: Double = RRArtifactCorrector.c2,
                              alpha: Double = RRArtifactCorrector.alpha) -> Detection {
        let rr = rrMs.map { $0 / 1000.0 } // seconds for thresholds
        guard rr.count >= 3 else {
            return Detection(ectopic: [], missed: [], extra: [], longShort: [])
        }
        let rrSec = prepareRR(rr)
        var drrs = prepareDRR(rrSec)
        let th1 = computeThreshold(drrs.map { abs($0) }, alpha: alpha, windowWidth: windowWidth)
        for i in 0..<drrs.count where th1[i] > 0 {
            drrs[i] /= th1[i]
        }
        let s12 = castS12(drrs)
        let s22 = castS22(drrs)
        let medRR = rollingMedian(rrSec, order: medfiltOrder)
        var mrrs = zip(rrSec, medRR).map { $0 - $1 }
        for i in 0..<mrrs.count where mrrs[i] < 0 { mrrs[i] *= 2 }
        let th2 = computeThreshold(mrrs.map { abs($0) }, alpha: alpha, windowWidth: windowWidth)
        for i in 0..<mrrs.count where th2[i] > 0 {
            mrrs[i] /= th2[i]
        }

        var ectopic: [Int] = []
        var missed: [Int] = []
        var extra: [Int] = []
        var longShort: [Int] = []

        var i = 0
        while i < rrSec.count - 2 {
            if abs(drrs[i]) <= 1 {
                i += 1
                continue
            }
            let eq1 = drrs[i] > 1 && s12[i] < (-c1 * drrs[i] - c2)
            let eq2 = drrs[i] < -1 && s12[i] > (-c1 * drrs[i] + c2)
            if eq1 || eq2 {
                ectopic.append(i)
                i += 1
                continue
            }
            if !(abs(drrs[i]) > 1 || abs(mrrs[i]) > 3) {
                i += 1
                continue
            }
            var candidates = [i]
            if abs(drrs[i + 1]) < abs(drrs[i + 2]) {
                candidates.append(i + 1)
            }
            var advanced = false
            for j in candidates {
                let eq3 = drrs[j] > 1 && s22[j] < -1
                let eq4 = abs(mrrs[j]) > 3
                let eq5 = drrs[j] < -1 && s22[j] > 1
                if !(eq3 || eq4 || eq5) { continue }
                let eq6 = abs(rrSec[j] / 2 - medRR[j]) < th2[j]
                let eq7 = j + 1 < rrSec.count && abs(rrSec[j] + rrSec[j + 1] - medRR[j]) < th2[j]
                if eq5 && eq7 {
                    extra.append(j)
                    i += 1
                    advanced = true
                    break
                }
                if eq3 && eq6 {
                    missed.append(j)
                    i += 1
                    advanced = true
                    break
                }
                longShort.append(j)
                i += 1
                advanced = true
                break
            }
            if !advanced { i += 1 }
        }
        return Detection(ectopic: ectopic, missed: missed, extra: extra, longShort: longShort)
    }

    /// Detect and correct artifacts; returns corrected series and per-input labels.
    public static func correct(_ rrMs: [Double], iterative: Bool = true) -> Result {
        let nInput = rrMs.count
        guard nInput > 0 else {
            return Result(correctedRR: [], inputLabels: [], nInput: 0, nArtifact: 0)
        }
        var labels = [RRBeatLabel](repeating: .normal, count: nInput)
        for i in 0..<nInput where rrMs[i] < rrMinMs || rrMs[i] > rrMaxMs {
            labels[i] = .flagged
        }
        var working = rangeFilterPreservingIndices(rrMs)
        if working.values.isEmpty {
            return Result(correctedRR: [], inputLabels: labels, nInput: nInput, nArtifact: nInput)
        }

        let initialDet = detect(working.values)
        markLabels(&labels, originalIndices: working.indices, detection: initialDet)
        working = applyCorrections(working, detection: initialDet)

        var lastArtifactCount = initialDet.allArtifactIndices.count
        if iterative {
            while true {
                let det = detect(working.values)
                let after = det.allArtifactIndices.count
                if after >= lastArtifactCount { break }
                working = applyCorrections(working, detection: det)
                lastArtifactCount = after
            }
        }

        let nArtifact = labels.filter { $0 != .normal }.count
        return Result(correctedRR: working.values, inputLabels: labels, nInput: nInput, nArtifact: nArtifact)
    }

    /// Per-window artifact ratio for R-R rows whose `ts` falls in `[start, end)`.
    public static func artifactRatio(inWindow rrMs: [Double], windowStart: Int, windowEnd: Int, rrTimestamps: [Int]) -> (ratio: Double, nInput: Int, nArtifact: Int) {
        guard rrMs.count == rrTimestamps.count, !rrMs.isEmpty else { return (0, 0, 0) }
        var windowRR: [Double] = []
        for i in 0..<rrMs.count where rrTimestamps[i] >= windowStart && rrTimestamps[i] < windowEnd {
            windowRR.append(rrMs[i])
        }
        let res = correct(windowRR, iterative: true)
        return (res.artifactRatio, res.nInput, res.nArtifact)
    }

    // MARK: - Range filter

    public static func rangeFilter(_ rr: [Double]) -> [Double] {
        rr.filter { $0 >= rrMinMs && $0 <= rrMaxMs }
    }

    private struct IndexedRR {
        var indices: [Int]
        var values: [Double]
    }

    private static func rangeFilterPreservingIndices(_ rr: [Double]) -> IndexedRR {
        var idx: [Int] = []
        var val: [Double] = []
        for (i, v) in rr.enumerated() where v >= rrMinMs && v <= rrMaxMs {
            idx.append(i)
            val.append(v)
        }
        return IndexedRR(indices: idx, values: val)
    }

    // MARK: - LT2019 internals

    private static func prepareRR(_ rr: [Double]) -> [Double] {
        var out = rr
        if out.count > 1 {
            out[0] = out[1...].reduce(0, +) / Double(out.count - 1)
        } else if out.count == 1 {
            out[0] = 1.0
        }
        return out
    }

    private static func prepareDRR(_ rr: [Double]) -> [Double] {
        guard !rr.isEmpty else { return [] }
        var d = [Double](repeating: 0, count: rr.count)
        for j in 1..<rr.count {
            d[j] = rr[j] - rr[j - 1]
        }
        if d.count > 1 {
            d[0] = d[1...].reduce(0, +) / Double(d.count - 1)
        }
        return d
    }

    private static func computeThreshold(_ signal: [Double], alpha: Double, windowWidth: Int) -> [Double] {
        guard !signal.isEmpty else { return [] }
        var th = [Double](repeating: 0, count: signal.count)
        let half = windowWidth / 2
        for i in 0..<signal.count {
            let lo = max(0, i - half)
            let hi = min(signal.count - 1, i + half)
            let slice = Array(signal[lo...hi]).sorted()
            let q1 = quantile(slice, 0.25)
            let q3 = quantile(slice, 0.75)
            th[i] = alpha * (q3 - q1) / 2.0
        }
        return th
    }

    private static func quantile(_ sorted: [Double], _ q: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let pos = q * Double(sorted.count - 1)
        let lo = Int(pos.rounded(.down))
        let hi = min(lo + 1, sorted.count - 1)
        let frac = pos - Double(lo)
        return sorted[lo] * (1 - frac) + sorted[hi] * frac
    }

    private static func rollingMedian(_ signal: [Double], order: Int) -> [Double] {
        guard !signal.isEmpty else { return [] }
        let half = order / 2
        var out = [Double](repeating: 0, count: signal.count)
        for i in 0..<signal.count {
            let lo = max(0, i - half)
            let hi = min(signal.count - 1, i + half)
            let slice = Array(signal[lo...hi]).sorted()
            out[i] = slice[slice.count / 2]
        }
        return out
    }

    private static func castS12(_ drrs: [Double]) -> [Double] {
        let pad = 2
        var padded = [Double](repeating: 0, count: drrs.count + 2 * pad)
        for i in 0..<drrs.count {
            padded[pad + i] = drrs[i]
        }
        for i in 0..<pad {
            padded[pad - 1 - i] = drrs[min(i, drrs.count - 1)]
            padded[pad + drrs.count + i] = drrs[max(0, drrs.count - 1 - i)]
        }
        var s12 = [Double](repeating: 0, count: drrs.count)
        for d in pad..<(pad + drrs.count) {
            let idx = d - pad
            if padded[d] > 0 {
                s12[idx] = max(padded[d - 1], padded[d + 1])
            } else if padded[d] < 0 {
                s12[idx] = min(padded[d - 1], padded[d + 1])
            }
        }
        return s12
    }

    private static func castS22(_ drrs: [Double]) -> [Double] {
        let pad = 2
        var padded = [Double](repeating: 0, count: drrs.count + 2 * pad)
        for i in 0..<drrs.count { padded[pad + i] = drrs[i] }
        for i in 0..<pad {
            padded[pad - 1 - i] = drrs[min(i, drrs.count - 1)]
            padded[pad + drrs.count + i] = drrs[max(0, drrs.count - 1 - i)]
        }
        var s22 = [Double](repeating: 0, count: drrs.count)
        for d in pad..<(pad + drrs.count) {
            let idx = d - pad
            if padded[d] >= 0 {
                s22[idx] = min(padded[d + 1], padded[d + 2])
            } else {
                s22[idx] = max(padded[d + 1], padded[d + 2])
            }
        }
        return s22
    }

    private static func markLabels(_ labels: inout [RRBeatLabel],
                                   originalIndices: [Int],
                                   detection: Detection) {
        func mark(_ idxs: [Int], as label: RRBeatLabel) {
            for j in idxs where j < originalIndices.count {
                let orig = originalIndices[j]
                if orig < labels.count { labels[orig] = label }
            }
        }
        mark(detection.ectopic, as: .ectopic)
        mark(detection.missed, as: .missed)
        mark(detection.extra, as: .extra)
        mark(detection.longShort, as: .longShort)
    }

    private static func applyCorrections(_ series: IndexedRR, detection: Detection) -> IndexedRR {
        var idx = series.indices
        var val = series.values
        // Extra: remove shorter beat of pair (delete index j+1 in RR series = merge)
        for j in detection.extra.sorted(by: >) where j + 1 < val.count {
            val[j] = (val[j] + val[j + 1]) * 1000 / 1000 // keep ms
            val.remove(at: j + 1)
            idx.remove(at: j + 1)
        }
        // Missed: split long interval
        for j in detection.missed.sorted(by: >) where j < val.count {
            let half = val[j] / 2.0
            val[j] = half
            val.insert(half, at: j + 1)
            idx.insert(idx[j], at: j + 1)
        }
        // Ectopic + long/short: interpolate from neighbors
        let misaligned = (detection.ectopic + detection.longShort).sorted()
        for j in misaligned where j > 0 && j < val.count - 1 {
            val[j] = (val[j - 1] + val[j + 1]) / 2.0
        }
        for j in misaligned where j == 0 && val.count > 1 {
            val[j] = val[1]
        }
        for j in misaligned where j == val.count - 1 && val.count > 1 {
            val[j] = val[val.count - 2]
        }
        return IndexedRR(indices: idx, values: val)
    }
}
