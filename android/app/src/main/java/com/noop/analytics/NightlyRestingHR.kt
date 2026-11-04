package com.noop.analytics

import com.noop.data.HrSample

/** Lowest 5-min mean HR on clean bins; 5th-percentile fallback. Swift twin: NightlyRestingHR.swift */
object NightlyRestingHR {
    const val ALGO_VERSION = 1

    data class Result(val bpm: Int?, val method: RestingHrMethod?, val suppressed: Boolean)

    fun compute(
        cleanBins: List<NightlyCleanBin>,
        hr: List<HrSample>,
        config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
    ): Result {
        if (cleanBins.isEmpty()) return Result(null, null, true)
        val binMeans = mutableListOf<Double>()
        for (bin in cleanBins) {
            val seg = hr.filter { it.ts in bin.binStartTs until bin.binEndTs }
            if (seg.isEmpty()) continue
            binMeans.add(seg.map { it.bpm.toDouble() }.average())
        }
        if (binMeans.size >= config.minRollingHrBins) {
            val m = binMeans.minOrNull() ?: return Result(null, null, true)
            return Result(m.roundToInt(), RestingHrMethod.MIN_ROLLING_5M, false)
        }
        val samples = mutableListOf<Double>()
        for (bin in cleanBins) {
            for (h in hr) {
                if (h.ts in bin.binStartTs until bin.binEndTs) samples.add(h.bpm.toDouble())
            }
        }
        if (samples.size < 5) return Result(null, null, true)
        val p5 = SleepStager.percentile(samples, 0.05) ?: return Result(null, null, true)
        return Result(p5.roundToInt(), RestingHrMethod.P5_FALLBACK, false)
    }
}
