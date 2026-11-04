import Foundation
import WhoopProtocol

// NightlyHRV.swift — quality-gated 5-min HRV; median across clean bins.
//
// Time domain: Task Force (1996) RMSSD, SDNN, pNN50; ln(RMSSD) for log-scale reporting.
// Poincaré SD1/SD2: Brennan et al. (2001) — SD1 = RMSSD/√2, SD2 from SDNN (RhythmScreener).
// Frequency domain: Lomb (1976), Scargle (1982) via HRVFreqDomain (Task Force 1996 bands).
// R-R cleaning: Lipponen & Tarvainen (2019) via RRArtifactCorrector per bin.

public enum NightlyHRV {

    public static let ALGO_VERSION = 1

    public struct BinMetrics: Equatable, Sendable {
        public let lnRmssd: Double?
        public let sdnn: Double?
        public let pnn50: Double?
        public let sd1: Double?
        public let sd2: Double?
        public let lfPower: Double?
        public let hfPower: Double?
        public let lfHf: Double?
    }

    public struct NightAggregate: Equatable, Sendable {
        public let lnRmssd: Double?
        public let sdnn: Double?
        public let pnn50: Double?
        public let sd1: Double?
        public let sd2: Double?
        public let lfPower: Double?
        public let hfPower: Double?
        public let lfHf: Double?
        public let suppressed: Bool
    }

    public static func compute(cleanBins: [NightlyCleanBin],
                               rr: [RRInterval],
                               config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) -> NightAggregate {
        let perBin = cleanBins.compactMap { bin -> BinMetrics? in
            metricsForBin(bin, rr: rr)
        }
        guard perBin.count >= config.minCleanHrvBins else {
            return NightAggregate(lnRmssd: nil, sdnn: nil, pnn50: nil, sd1: nil, sd2: nil,
                                  lfPower: nil, hfPower: nil, lfHf: nil, suppressed: true)
        }
        return NightAggregate(
            lnRmssd: medianOptional(perBin.compactMap(\.lnRmssd)),
            sdnn: medianOptional(perBin.compactMap(\.sdnn)),
            pnn50: medianOptional(perBin.compactMap(\.pnn50)),
            sd1: medianOptional(perBin.compactMap(\.sd1)),
            sd2: medianOptional(perBin.compactMap(\.sd2)),
            lfPower: medianOptional(perBin.compactMap(\.lfPower)),
            hfPower: medianOptional(perBin.compactMap(\.hfPower)),
            lfHf: medianOptional(perBin.compactMap(\.lfHf)),
            suppressed: false
        )
    }

    static func metricsForBin(_ bin: NightlyCleanBin, rr: [RRInterval]) -> BinMetrics? {
        let seg = rr.filter { $0.ts >= bin.binStartTs && $0.ts < bin.binEndTs }
        guard seg.count >= 3 else { return nil }
        let raw = seg.map { Double($0.rrMs) }
        let corrected = RRArtifactCorrector.correct(raw, iterative: true).correctedRR
        guard corrected.count >= 2 else { return nil }
        let hrv = HRVAnalyzer.analyze(rawRR: corrected)
        guard hrv.nClean >= 2 else { return nil }
        let lnRmssd = hrv.rmssd.map { log($0) }
        let stats = RhythmScreener.computeStats(HRVAnalyzer.rangeFilter(corrected))
        let bands = HRVFreqDomain.freqDomain(rawRR: corrected)
        return BinMetrics(
            lnRmssd: lnRmssd,
            sdnn: hrv.sdnn,
            pnn50: hrv.pnn50,
            sd1: stats.sd1,
            sd2: stats.sd2,
            lfPower: bands?.lf,
            hfPower: bands?.hf,
            lfHf: bands?.lfhf
        )
    }

    private static func medianOptional(_ values: [Double]) -> Double? {
        NightlyPhysiologyStats.median(values)
    }
}
