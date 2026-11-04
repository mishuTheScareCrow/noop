import Foundation
import WhoopProtocol

// NightlySpO2Trend.swift — APPROXIMATE red/IR ratio trend (non-diagnostic; no calibrated SpO2 %).
//
// See Spo2ReTrace: absolute % from raw ADC is intentionally not fabricated. This module tracks
// relative ratio mean/min and desaturation-like events vs the night's median ratio.

public enum NightlySpO2Trend {

    public static let ALGO_VERSION = 1
    public static let ratioEpsilon = 1.0

    public struct Result: Equatable, Sendable {
        public let ratioMean: Double?
        public let ratioMin: Double?
        public let desatEvents: Int?
        public let suppressed: Bool
    }

    public static func compute(cleanBins: [NightlyCleanBin],
                               spo2: [SpO2Sample],
                               nightStart: Int,
                               nightEnd: Int,
                               config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) -> Result {
        let inNight = spo2.filter { $0.ts >= nightStart && $0.ts <= nightEnd }
        guard !inNight.isEmpty else {
            return Result(ratioMean: nil, ratioMin: nil, desatEvents: nil, suppressed: true)
        }
        var ratios: [(ts: Int, ratio: Double)] = []
        for s in inNight {
            guard cleanBins.contains(where: { s.ts >= $0.binStartTs && s.ts < $0.binEndTs }) else { continue }
            let r = Double(s.red) / max(Double(s.ir), ratioEpsilon)
            ratios.append((s.ts, r))
        }
        guard !ratios.isEmpty else {
            return Result(ratioMean: nil, ratioMin: nil, desatEvents: nil, suppressed: true)
        }
        let values = ratios.map(\.ratio)
        let mean = values.reduce(0, +) / Double(values.count)
        let minV = values.min() ?? mean
        let threshold = mean * (1 - config.spo2DesatDropFrac)
        let events = countDesatEvents(ratios: ratios, threshold: threshold, minDurationSec: config.spo2DesatMinSec)
        return Result(ratioMean: mean, ratioMin: minV, desatEvents: events, suppressed: false)
    }

    static func countDesatEvents(ratios: [(ts: Int, ratio: Double)],
                                 threshold: Double,
                                 minDurationSec: Int) -> Int {
        var events = 0
        var runStart: Int?
        var lastTs: Int?
        for item in ratios.sorted(by: { $0.ts < $1.ts }) {
            if item.ratio < threshold {
                if runStart == nil { runStart = item.ts }
                lastTs = item.ts
            } else if let start = runStart, let end = lastTs {
                if end - start + 1 >= minDurationSec { events += 1 }
                runStart = nil
                lastTs = nil
            }
        }
        if let start = runStart, let end = lastTs, end - start + 1 >= minDurationSec {
            events += 1
        }
        return events
    }
}
