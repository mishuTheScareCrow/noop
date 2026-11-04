import Foundation
import WhoopProtocol

// NightlyQualityGate.swift — 5-minute bins over main sleep, gated by 30 s signal-quality epochs.

public enum NightlyQualityGate {

    public static let ALGO_VERSION = 1

    /// Select clean 300 s bins inside `[nightStart, nightEnd)` using overlapping 30 s quality windows.
    public static func cleanBins(nightStart: Int,
                                 nightEnd: Int,
                                 hr: [HRSample],
                                 qualityWindows: [SignalQualityWindow],
                                 config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) -> [NightlyCleanBin] {
        guard nightEnd > nightStart else { return [] }
        let qualityByStart = Dictionary(uniqueKeysWithValues: qualityWindows.map { ($0.windowStartTs, $0) })
        let epochSec = SignalQualityAlgo.defaultEpochSec
        var out: [NightlyCleanBin] = []
        var binStart = (nightStart / NightlyPhysiologyAlgo.binSec) * NightlyPhysiologyAlgo.binSec
        while binStart < nightEnd {
            let binEnd = min(binStart + NightlyPhysiologyAlgo.binSec, nightEnd)
            if binEnd <= binStart {
                binStart += NightlyPhysiologyAlgo.binSec
                continue
            }
            if isBinClean(binStart: binStart, binEnd: binEnd,
                          hr: hr, qualityByStart: qualityByStart,
                          epochSec: epochSec, config: config) {
                let qs = overlappingQualities(binStart: binStart, binEnd: binEnd,
                                              epochSec: epochSec, qualityByStart: qualityByStart)
                let meanQ = qs.isEmpty ? 0 : qs.reduce(0, +) / Double(qs.count)
                out.append(NightlyCleanBin(binStartTs: binStart, binEndTs: binEnd, meanQuality: meanQ))
            }
            binStart += NightlyPhysiologyAlgo.binSec
        }
        return out
    }

    public static func aggregateQuality(_ bins: [NightlyCleanBin]) -> Double {
        guard !bins.isEmpty else { return 0 }
        return bins.map(\.meanQuality).reduce(0, +) / Double(bins.count)
    }

    private static func isBinClean(binStart: Int,
                                   binEnd: Int,
                                   hr: [HRSample],
                                   qualityByStart: [Int: SignalQualityWindow],
                                   epochSec: Int,
                                   config: NightlyPhysiologyConfig) -> Bool {
        var wStart = signalQualityWindowStart(ts: binStart, epochSec: epochSec)
        var qualities: [Double] = []
        while wStart < binEnd {
            guard let w = qualityByStart[wStart] else { return false }
            if !w.isStillForPpgMetrics(minQuality: config.minQuality) { return false }
            qualities.append(w.quality)
            wStart += epochSec
        }
        guard !qualities.isEmpty else { return false }
        let hrSeconds = Set(hr.filter { $0.ts >= binStart && $0.ts < binEnd }.map(\.ts))
        let coverage = Double(hrSeconds.count) / Double(max(binEnd - binStart, 1))
        return coverage >= config.minHrCoverageFrac
    }

    private static func overlappingQualities(binStart: Int,
                                             binEnd: Int,
                                             epochSec: Int,
                                             qualityByStart: [Int: SignalQualityWindow]) -> [Double] {
        var wStart = signalQualityWindowStart(ts: binStart, epochSec: epochSec)
        var qs: [Double] = []
        while wStart < binEnd {
            if let w = qualityByStart[wStart] { qs.append(w.quality) }
            wStart += epochSec
        }
        return qs
    }
}
