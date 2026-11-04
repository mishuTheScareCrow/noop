import Foundation

// NightlyPhysiologyComputer.swift — orchestrates signal-quality-gated nightly physiology metrics.

public enum NightlyPhysiologyComputer {

    public static let ALGO_VERSION = NightlyPhysiologyAlgo.ALGO_VERSION

    public static func compute(_ input: NightlyPhysiologyInput) -> NightlyPhysiologyResult {
        let clean = NightlyQualityGate.cleanBins(
            nightStart: input.nightStartTs,
            nightEnd: input.nightEndTs,
            hr: input.hr,
            qualityWindows: input.qualityWindows,
            config: input.config
        )
        let aggQ = NightlyQualityGate.aggregateQuality(clean)
        var suppressed = SuppressedMetrics()

        let rhr = NightlyRestingHR.compute(cleanBins: clean, hr: input.hr, config: input.config)
        if rhr.suppressed { suppressed.insert(.restingHr) }

        let hrv = NightlyHRV.compute(cleanBins: clean, rr: input.rr, config: input.config)
        if hrv.suppressed { suppressed.insert(.hrv) }

        let resp = NightlyRespRate.compute(cleanBins: clean, rr: input.rr, resp: input.resp, config: input.config)
        if resp.suppressed { suppressed.insert(.resp) }

        let skin = NightlySkinTemp.compute(
            cleanBins: clean, hr: input.hr, skinTemp: input.skinTemp,
            nightStart: input.nightStartTs, nightEnd: input.nightEndTs,
            baseline: input.skinTempBaseline, family: input.skinTempFamily,
            config: input.config
        )
        if skin.suppressed { suppressed.insert(.skinTemp) }

        let spo2 = NightlySpO2Trend.compute(
            cleanBins: clean, spo2: input.spo2,
            nightStart: input.nightStartTs, nightEnd: input.nightEndTs,
            config: input.config
        )
        if spo2.suppressed { suppressed.insert(.spo2) }

        return NightlyPhysiologyResult(
            day: input.day,
            nightStartTs: input.nightStartTs,
            nightEndTs: input.nightEndTs,
            restingHrBpm: rhr.bpm,
            restingHrMethod: rhr.method,
            lnRmssd: hrv.lnRmssd,
            sdnn: hrv.sdnn,
            pnn50: hrv.pnn50,
            sd1: hrv.sd1,
            sd2: hrv.sd2,
            lfPower: hrv.lfPower,
            hfPower: hrv.hfPower,
            lfHf: hrv.lfHf,
            respRateBpm: resp.rateBpm,
            respConfidence: resp.confidence,
            skinTempMeanC: skin.meanC,
            skinTempDevC: skin.devC,
            spo2RatioMean: spo2.ratioMean,
            spo2RatioMin: spo2.ratioMin,
            spo2DesatEvents: spo2.desatEvents,
            aggregateQuality: aggQ,
            nCleanBins: clean.count,
            suppressed: suppressed
        )
    }
}
