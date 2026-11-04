package com.noop.analytics

/** Orchestrates signal-quality-gated nightly physiology metrics. Swift twin: NightlyPhysiologyComputer.swift */
object NightlyPhysiologyComputer {
    const val ALGO_VERSION = NightlyPhysiologyAlgo.ALGO_VERSION

    fun compute(input: NightlyPhysiologyInput): NightlyPhysiologyResult {
        val clean = NightlyQualityGate.cleanBins(
            input.nightStartTs,
            input.nightEndTs,
            input.hr,
            input.qualityWindows,
            input.config,
        )
        val aggQ = NightlyQualityGate.aggregateQuality(clean)
        var suppressed = SuppressedMetrics.NONE

        val rhr = NightlyRestingHR.compute(clean, input.hr, input.config)
        if (rhr.suppressed) suppressed = suppressed + SuppressedMetrics.RESTING_HR

        val hrv = NightlyHRV.compute(clean, input.rr, input.config)
        if (hrv.suppressed) suppressed = suppressed + SuppressedMetrics.HRV

        val resp = NightlyRespRate.compute(clean, input.rr, input.resp, input.config)
        if (resp.suppressed) suppressed = suppressed + SuppressedMetrics.RESP

        val skin = NightlySkinTemp.compute(
            clean, input.hr, input.skinTemp,
            input.nightStartTs, input.nightEndTs,
            input.skinTempBaseline, input.skinTempFamily, input.config,
        )
        if (skin.suppressed) suppressed = suppressed + SuppressedMetrics.SKIN_TEMP

        val spo2 = NightlySpO2Trend.compute(
            clean, input.spo2, input.nightStartTs, input.nightEndTs, input.config,
        )
        if (spo2.suppressed) suppressed = suppressed + SuppressedMetrics.SPO2

        return NightlyPhysiologyResult(
            day = input.day,
            nightStartTs = input.nightStartTs,
            nightEndTs = input.nightEndTs,
            restingHrBpm = rhr.bpm,
            restingHrMethod = rhr.method,
            lnRmssd = hrv.lnRmssd,
            sdnn = hrv.sdnn,
            pnn50 = hrv.pnn50,
            sd1 = hrv.sd1,
            sd2 = hrv.sd2,
            lfPower = hrv.lfPower,
            hfPower = hrv.hfPower,
            lfHf = hrv.lfHf,
            respRateBpm = resp.rateBpm,
            respConfidence = resp.confidence,
            skinTempMeanC = skin.meanC,
            skinTempDevC = skin.devC,
            spo2RatioMean = spo2.ratioMean,
            spo2RatioMin = spo2.ratioMin,
            spo2DesatEvents = spo2.desatEvents,
            aggregateQuality = aggQ,
            nCleanBins = clean.size,
            suppressed = suppressed,
        )
    }
}
