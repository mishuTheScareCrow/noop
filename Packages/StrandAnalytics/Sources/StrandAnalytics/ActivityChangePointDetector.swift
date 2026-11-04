import Foundation
import WhoopProtocol

/// Change-point segmentation on HR + motion (+ optional step rate) for activity bout boundaries.
///
/// Binary segmentation with squared-error cost and a per-changepoint penalty (PELT-style pruning).
/// See Killick & Eckley (2014) for changepoint detection with linear cost; this is a lightweight
/// on-device variant tuned for 1 Hz HR alignment.
public enum ActivityChangePointDetector {

    public static let ALGO_VERSION = 1
    public static let minSegmentS = 5 * 60
    public static let penalty = 8.0
    public static let restingMarginBPM = 15.0
    public static let lowMotionThreshold = 0.08

    public struct ActivitySegment: Equatable, Sendable {
        public let start: Int
        public let end: Int
        public let meanHR: Double
        public let meanMotion: Double
        public let boundaryConfidence: Double
    }

    public struct FeatureRow: Equatable, Sendable {
        public let ts: Int
        public let hr: Double
        public let motion: Double
        public let stepRate: Double
    }

    public static func buildFeatures(hr: [HRSample], gravity: [GravitySample],
                                     steps: [StepSample]) -> [FeatureRow] {
        let motion = WorkoutDetector.activitySeries(gravity)
        let hrClean = hr.sorted { $0.ts < $1.ts }
        guard !hrClean.isEmpty else { return [] }
        let mTs = motion.map(\.ts)
        let mVal = motion.map(\.intensity)
        var stepTs: [Int] = []
        var stepRate: [Double] = []
        let sortedSteps = steps.sorted { $0.ts < $1.ts }
        for i in 1..<sortedSteps.count {
            let dt = Double(sortedSteps[i].ts - sortedSteps[i - 1].ts)
            guard dt > 0 else { continue }
            let delta = (sortedSteps[i].counter - sortedSteps[i - 1].counter) & 0xFFFF
            if delta >= 1 && delta < ActivityPedometer.maxStepDelta {
                stepTs.append(sortedSteps[i].ts)
                stepRate.append(Double(delta) / dt)
            }
        }
        return hrClean.map { h in
            let mot = WorkoutDetector.nearest(mTs, mVal, h.ts, WorkoutDetector.alignToleranceS) ?? 0
            let sr = WorkoutDetector.nearest(stepTs, stepRate, h.ts, WorkoutDetector.alignToleranceS) ?? 0
            return FeatureRow(ts: h.ts, hr: Double(h.bpm), motion: mot, stepRate: sr)
        }
    }

    static func segmentCost(_ rows: ArraySlice<FeatureRow>) -> Double {
        guard !rows.isEmpty else { return 0 }
        let hrs = rows.map(\.hr)
        let mots = rows.map(\.motion)
        let meanH = hrs.reduce(0, +) / Double(hrs.count)
        let meanM = mots.reduce(0, +) / Double(mots.count)
        var sse = 0.0
        for r in rows {
            sse += (r.hr - meanH) * (r.hr - meanH) + (r.motion - meanM) * (r.motion - meanM)
        }
        return sse
    }

    static func binarySegment(_ rows: [FeatureRow]) -> [Int] {
        guard rows.count >= 4 else { return [] }
        var bestSplit = -1
        var bestGain = -Double.infinity
        let total = segmentCost(rows[0..<rows.count])
        for i in 2..<(rows.count - 2) {
            let left = segmentCost(rows[0..<i])
            let right = segmentCost(rows[i..<rows.count])
            let gain = total - left - right - penalty
            if gain > bestGain {
                bestGain = gain
                bestSplit = i
            }
        }
        if bestSplit < 0 || bestGain <= 0 { return [] }
        var splits = [bestSplit]
        splits.append(contentsOf: binarySegment(Array(rows[0..<bestSplit])))
        splits.append(contentsOf: binarySegment(Array(rows[bestSplit..<rows.count])))
        return splits.sorted()
    }

    public static func detect(hr: [HRSample], gravity: [GravitySample], steps: [StepSample],
                              restingHR: Double) -> [ActivitySegment] {
        let rows = buildFeatures(hr: hr, gravity: gravity, steps: steps)
        guard rows.count >= 60 else { return [] }
        let splits = binarySegment(rows)
        var bounds = [0] + splits + [rows.count]
        bounds = Array(Set(bounds)).sorted()
        var segments: [ActivitySegment] = []
        for i in 0..<(bounds.count - 1) {
            let lo = bounds[i], hi = bounds[i + 1]
            guard hi > lo else { continue }
            let slice = rows[lo..<hi]
            let start = slice.first!.ts
            let end = slice.last!.ts
            let dur = end - start
            if dur < minSegmentS { continue }
            let meanH = slice.map(\.hr).reduce(0, +) / Double(slice.count)
            let meanM = slice.map(\.motion).reduce(0, +) / Double(slice.count)
            let elevated = meanH >= restingHR + restingMarginBPM
            let moving = meanM >= WorkoutDetector.motionThreshold * 0.5
            if !elevated && !moving { continue }
            if meanH < restingHR + restingMarginBPM && meanM < lowMotionThreshold { continue }
            let conf = min(1.0, Double(dur) / 3600.0) * (elevated ? 0.85 : 0.5)
            segments.append(ActivitySegment(start: start, end: end, meanHR: meanH,
                                            meanMotion: meanM, boundaryConfidence: conf))
        }
        return mergeAdjacent(segments, maxGapS: Int(WorkoutDetector.mergeGapS))
    }

    static func mergeAdjacent(_ segs: [ActivitySegment], maxGapS: Int) -> [ActivitySegment] {
        guard !segs.isEmpty else { return [] }
        var out: [ActivitySegment] = []
        var cur = segs[0]
        for s in segs.dropFirst() {
            if s.start - cur.end <= maxGapS {
                let dur = Double(cur.end - cur.start + s.end - s.start)
                let w1 = Double(cur.end - cur.start) / dur
                let w2 = Double(s.end - s.start) / dur
                cur = ActivitySegment(
                    start: cur.start, end: s.end,
                    meanHR: cur.meanHR * w1 + s.meanHR * w2,
                    meanMotion: cur.meanMotion * w1 + s.meanMotion * w2,
                    boundaryConfidence: min(cur.boundaryConfidence, s.boundaryConfidence))
            } else {
                out.append(cur)
                cur = s
            }
        }
        out.append(cur)
        return out
    }
}
