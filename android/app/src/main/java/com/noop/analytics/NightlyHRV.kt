package com.noop.analytics

import com.noop.data.RrInterval
import kotlin.math.ln

/** Quality-gated 5-min HRV; median across clean bins. Swift twin: NightlyHRV.swift */
object NightlyHRV {
    const val ALGO_VERSION = 1

    data class BinMetrics(
        val lnRmssd: Double?,
        val sdnn: Double?,
        val pnn50: Double?,
        val sd1: Double?,
        val sd2: Double?,
        val lfPower: Double?,
        val hfPower: Double?,
        val lfHf: Double?,
    )

    data class NightAggregate(
        val lnRmssd: Double?,
        val sdnn: Double?,
        val pnn50: Double?,
        val sd1: Double?,
        val sd2: Double?,
        val lfPower: Double?,
        val hfPower: Double?,
        val lfHf: Double?,
        val suppressed: Boolean,
    )

    fun compute(
        cleanBins: List<NightlyCleanBin>,
        rr: List<RrInterval>,
        config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
    ): NightAggregate {
        val perBin = cleanBins.mapNotNull { metricsForBin(it, rr) }
        if (perBin.size < config.minCleanHrvBins) {
            return NightAggregate(null, null, null, null, null, null, null, null, true)
        }
        return NightAggregate(
            lnRmssd = medianOptional(perBin.mapNotNull { it.lnRmssd }),
            sdnn = medianOptional(perBin.mapNotNull { it.sdnn }),
            pnn50 = medianOptional(perBin.mapNotNull { it.pnn50 }),
            sd1 = medianOptional(perBin.mapNotNull { it.sd1 }),
            sd2 = medianOptional(perBin.mapNotNull { it.sd2 }),
            lfPower = medianOptional(perBin.mapNotNull { it.lfPower }),
            hfPower = medianOptional(perBin.mapNotNull { it.hfPower }),
            lfHf = medianOptional(perBin.mapNotNull { it.lfHf }),
            suppressed = false,
        )
    }

    internal fun metricsForBin(bin: NightlyCleanBin, rr: List<RrInterval>): BinMetrics? {
        val seg = rr.filter { it.ts in bin.binStartTs until bin.binEndTs }
        if (seg.size < 3) return null
        val raw = seg.map { it.rrMs.toDouble() }
        val corrected = RRArtifactCorrector.correct(raw, iterative = true).correctedRR
        if (corrected.size < 2) return null
        val hrv = HRVAnalyzer.analyzeRaw(corrected)
        if (hrv.nClean < 2) return null
        val lnRmssd = hrv.rmssd?.let { ln(it) }
        val stats = RhythmScreener.computeStats(HRVAnalyzer.rangeFilter(corrected))
        val bands = HrvFreqDomain.freqDomainRaw(corrected)
        return BinMetrics(
            lnRmssd = lnRmssd,
            sdnn = hrv.sdnn,
            pnn50 = hrv.pnn50,
            sd1 = stats.sd1,
            sd2 = stats.sd2,
            lfPower = bands?.lf,
            hfPower = bands?.hf,
            lfHf = bands?.lfhf,
        )
    }

    private fun medianOptional(values: List<Double>): Double? = NightlyPhysiologyStats.median(values)
}
