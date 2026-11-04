import Foundation
import WhoopProtocol

// SleepWakeActigraphy.swift — Stage A shadow sleep/wake from gravity-derived actigraphy epochs.
//
// Motion proxy: summed |Δgravity| per 30 s epoch (WHOOP stores gravitySample, not raw wrist IMU).
// Cole–Kripke: te Lindert 30 s weights (same as SleepStager / standard actigraphy literature).
// Sadeh et al. 1994: logistic sleep/wake on 1-minute activity (sum of two 30 s epochs), with
// log-activity and circadian sin/cos terms; iterative prior-epoch sleep state S, S2.
// Fusion default: sleep iff BOTH classifiers agree (intersection).

public enum SleepWakeActigraphy {

    public static let ckWeights: [Double] = SleepStager.ckWeights
    public static let ckScale: Double = SleepStager.ckScale
    public static let ckBack: Int = SleepStager.ckBack
    public static let ckCountDivisor: Double = SleepStager.ckCountDivisor
    public static let ckCountClip: Double = SleepStager.ckCountClip

    public struct ActivityEpochGrid: Equatable, Sendable {
        public let start: Double
        public let end: Double
        public let edges: [Double]
        public let counts: [Double]
        public var nEpochs: Int { counts.count }
    }

    // MARK: - Cole–Kripke (shared with SleepStager)

    public static func rescaleCounts(_ counts: [Double]) -> [Double] {
        counts.map { min($0 / ckCountDivisor, ckCountClip) }
    }

    public static func coleKripke(_ rescaled: [Double]) -> [Bool] {
        let n = rescaled.count
        var flags: [Bool] = []
        flags.reserveCapacity(n)
        for i in 0..<n {
            var si = 0.0
            for (k, w) in ckWeights.enumerated() {
                let j = i - ckBack + k
                let a = (j >= 0 && j < n) ? rescaled[j] : 0.0
                si += w * a
            }
            si *= ckScale
            flags.append(si < 1.0)
        }
        return flags
    }

    // MARK: - Sadeh 1994 (1-minute bins)

    /// Classify 1-minute activity bins; returns one bool per minute index.
    static func sadehMinuteSleep(activityPerMin: [Double],
                                  minuteOfDay: [Double],
                                  initialSleep: Bool = false) -> [Bool] {
        guard !activityPerMin.isEmpty else { return [] }
        var out: [Bool] = []
        out.reserveCapacity(activityPerMin.count)
        var prevSleep = initialSleep
        var prev2Sleep = initialSleep
        for i in 0..<activityPerMin.count {
            let act = max(activityPerMin[i], 0)
            let lnAct = log(act + 1.0)
            let t = minuteOfDay[i]
            let sinT = sin(2.0 * Double.pi * t / 1440.0)
            let cosT = cos(2.0 * Double.pi * t / 1440.0)
            let s: Double = prevSleep ? 1.0 : 0.0
            let s2: Double = prev2Sleep ? 1.0 : 0.0
            let score = 7.601
                - 0.679 * lnAct
                + 0.015 * sinT
                + 0.008 * cosT
                - 1.864 * s
                + 20.536 * lnAct * s
                - 5.519 * lnAct * s2
            let sleep = score >= 0
            out.append(sleep)
            prev2Sleep = prevSleep
            prevSleep = sleep
        }
        return out
    }

    static func minuteOfDay(unixSec: Double, tzOffsetSeconds: Int) -> Double {
        let local = unixSec + Double(tzOffsetSeconds)
        let mod = local.truncatingRemainder(dividingBy: 86_400.0)
        let positive = mod >= 0 ? mod : mod + 86_400.0
        return positive / 60.0
    }

    static func sadehPer30sEpoch(grid: ActivityEpochGrid, tzOffsetSeconds: Int) -> [Bool] {
        let n = grid.nEpochs
        if n == 0 { return [] }
        var perEpoch: [Bool] = []
        perEpoch.reserveCapacity(n)
        var minActs: [Double] = []
        var minTimes: [Double] = []
        var i = 0
        while i < n {
            let a0 = grid.counts[i]
            let a1 = (i + 1 < n) ? grid.counts[i + 1] : 0
            minActs.append(a0 + a1)
            let mid = grid.edges[i] + SleepWakeActigraphyAlgo.epochSec / 2.0
            minTimes.append(minuteOfDay(unixSec: mid, tzOffsetSeconds: tzOffsetSeconds))
            i += 2
        }
        let minFlags = sadehMinuteSleep(activityPerMin: minActs, minuteOfDay: minTimes)
        for e in 0..<n {
            let m = e / 2
            let sleep = m < minFlags.count ? minFlags[m] : false
            perEpoch.append(sleep)
        }
        return perEpoch
    }

    public static func fuseSleepEpochs(ck: [Bool], sadeh: [Bool],
                                       rule: SleepWakeFusionRule = .intersection) -> [Bool] {
        let n = min(ck.count, sadeh.count)
        switch rule {
        case .intersection:
            return (0..<n).map { ck[$0] && sadeh[$0] }
        }
    }

    // MARK: - Epoch grid from gravity

    public static func buildActivityGrid(gravity: [GravitySample],
                                         rangeStart: Int,
                                         rangeEnd: Int) -> ActivityEpochGrid {
        let grav = gravity.filter { $0.ts >= rangeStart && $0.ts <= rangeEnd }.sorted { $0.ts < $1.ts }
        if grav.count < 2 {
            return ActivityEpochGrid(start: Double(rangeStart), end: Double(rangeEnd),
                                     edges: [Double(rangeStart)], counts: [])
        }
        let start = Double(rangeStart)
        let end = Double(max(rangeEnd, grav.last!.ts))
        let deltas = SleepStager.gravityDeltas(grav)
        let times = grav.map { $0.ts }
        let nEpochs = max(1, Int(ceil((end - start) / SleepWakeActigraphyAlgo.epochSec)))
        var edges = (0...nEpochs).map { start + Double($0) * SleepWakeActigraphyAlgo.epochSec }
        edges[nEpochs] = max(edges[nEpochs], end)
        var counts = [Double](repeating: 0, count: nEpochs)
        func idx(_ ts: Double) -> Int? {
            if ts < start || ts >= end {
                if ts == end { return nEpochs - 1 }
                return nil
            }
            let i = Int((ts - start) / SleepWakeActigraphyAlgo.epochSec)
            return min(i, nEpochs - 1)
        }
        for (t, d) in zip(times, deltas) {
            guard let i = idx(Double(t)) else { continue }
            counts[i] += d
        }
        return ActivityEpochGrid(start: start, end: end, edges: edges, counts: counts)
    }

    // MARK: - Bouts → sessions

    /// Contiguous sleep epochs; break on wake gap > maxGapSec.
    static func contiguousSleepBouts(sleepFlags: [Bool], edges: [Double], maxGapSec: Int) -> [(start: Int, end: Int)] {
        guard !sleepFlags.isEmpty else { return [] }
        var bouts: [(Int, Int)] = []
        var runStart: Int?
        var lastSleepEdge: Double?
        for i in 0..<sleepFlags.count {
            if sleepFlags[i] {
                if runStart == nil { runStart = Int(edges[i].rounded()) }
                lastSleepEdge = edges[i + 1]
            } else if let rs = runStart, let le = lastSleepEdge {
                let gap = edges[i] - le
                if gap > Double(maxGapSec) {
                    bouts.append((rs, Int(le.rounded())))
                    runStart = nil
                    lastSleepEdge = nil
                }
            }
        }
        if let rs = runStart, let le = lastSleepEdge {
            bouts.append((rs, Int(le.rounded())))
        }
        return bouts
    }

    public static func metrics(forBout start: Int, end: Int,
                               sleepFlags: [Bool], edges: [Double]) -> SleepWakeMetrics {
        let tib = Double(max(end - start, 0))
        guard tib > 0, !sleepFlags.isEmpty else {
            return SleepWakeMetrics(tibSec: tib, tstSec: 0, solSec: 0, wasoSec: 0, efficiency: 0)
        }
        var tst = 0.0
        var sol = 0.0
        var waso = 0.0
        var firstSleepIdx: Int?
        var lastSleepIdx: Int?
        for i in 0..<sleepFlags.count {
            let e0 = edges[i]
            let e1 = edges[i + 1]
            if e1 <= Double(start) || e0 >= Double(end) { continue }
            if sleepFlags[i] {
                if firstSleepIdx == nil { firstSleepIdx = i }
                lastSleepIdx = i
            }
        }
        for i in 0..<sleepFlags.count {
            let e0 = edges[i]
            let e1 = edges[i + 1]
            if e1 <= Double(start) || e0 >= Double(end) { continue }
            let segStart = max(e0, Double(start))
            let segEnd = min(e1, Double(end))
            let dur = max(segEnd - segStart, 0)
            if sleepFlags[i] {
                tst += dur
            } else if let f = firstSleepIdx, let l = lastSleepIdx, i >= f, i <= l {
                waso += dur
            }
        }
        if let f = firstSleepIdx {
            let segStart = max(edges[f], Double(start))
            sol = max(segStart - Double(start), 0)
        }
        let eff = tib > 0 ? min(max(tst / tib, 0), 1) : 0
        return SleepWakeMetrics(tibSec: tib, tstSec: tst, solSec: sol, wasoSec: waso, efficiency: eff)
    }

    public static func labelMainAndNaps(_ bouts: [(start: Int, end: Int)],
                                        sleepFlags: [Bool], edges: [Double],
                                        tzOffsetSeconds: Int,
                                        habitualMidsleepSec: Int? = nil) -> [SleepWakeSession] {
        guard !bouts.isEmpty else { return [] }
        let blocks = bouts.map { SleepStageTotals.NightBlock(start: $0.start, end: $0.end) }
        let mainIdx = SleepStageTotals.mainNightIndex(blocks, offsetSec: tzOffsetSeconds,
                                                      habitualMidsleepSec: habitualMidsleepSec) ?? 0
        return bouts.enumerated().map { idx, b in
            let m = metrics(forBout: b.start, end: b.end, sleepFlags: sleepFlags, edges: edges)
            let isMain = idx == mainIdx
            return SleepWakeSession(start: b.start, end: b.end, isMain: isMain, isNap: !isMain, metrics: m)
        }
    }

    public static func detectSessions(gravity: [GravitySample],
                                    hr: [HRSample] = [],
                                    rangeStart: Int,
                                    rangeEnd: Int,
                                    tzOffsetSeconds: Int = 0,
                                    habitualMidsleepSec: Int? = nil,
                                    config: SleepWakeActigraphyConfig = SleepWakeActigraphyConfig()) -> SleepWakeActigraphyResult {
        let grid = buildActivityGrid(gravity: gravity, rangeStart: rangeStart, rangeEnd: rangeEnd)
        guard grid.nEpochs > 0 else { return SleepWakeActigraphyResult(sessions: []) }
        let rescaled = rescaleCounts(grid.counts)
        let ck = coleKripke(rescaled)
        let sd = sadehPer30sEpoch(grid: grid, tzOffsetSeconds: tzOffsetSeconds)
        let fused = fuseSleepEpochs(ck: ck, sadeh: sd, rule: config.fusion)
        let maxGapSec = config.maxGapMin * 60
        var bouts = contiguousSleepBouts(sleepFlags: fused, edges: grid.edges, maxGapSec: maxGapSec)
        let minSec = config.minSleepMin * 60
        bouts = bouts.filter { $0.end - $0.start >= minSec }
        if config.applyHrConfirm {
            let baseline = SleepStager.hrBaseline(hr.sorted { $0.ts < $1.ts })
            bouts = bouts.filter { bout in
                let p = SleepStager.Period(stage: "sleep", start: bout.start, end: bout.end)
                return SleepStager.confirmSleepWithHR(p, hr: hr, baseline: baseline)
            }
        }
        let sessions = labelMainAndNaps(bouts, sleepFlags: fused, edges: grid.edges,
                                        tzOffsetSeconds: tzOffsetSeconds,
                                        habitualMidsleepSec: habitualMidsleepSec)
        return SleepWakeActigraphyResult(sessions: sessions)
    }
}
