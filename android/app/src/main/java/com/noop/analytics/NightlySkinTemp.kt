package com.noop.analytics

import com.noop.data.HrSample
import com.noop.data.SkinTempSample
import com.noop.protocol.DeviceFamily

/** In-bed wear-gated mean and baseline deviation. Swift twin: NightlySkinTemp.swift */
object NightlySkinTemp {
    const val ALGO_VERSION = 1

    data class Result(val meanC: Double?, val devC: Double?, val suppressed: Boolean)

    fun compute(
        cleanBins: List<NightlyCleanBin>,
        hr: List<HrSample>,
        skinTemp: List<SkinTempSample>,
        nightStart: Long,
        nightEnd: Long,
        baseline: BaselineState?,
        family: DeviceFamily,
        config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
    ): Result {
        if (cleanBins.isEmpty() || skinTemp.isEmpty()) return Result(null, null, true)
        val session = DetectedSleep(
            start = nightStart,
            end = nightEnd,
            efficiency = 0.0,
            stages = emptyList(),
            restingHR = null,
            avgHRV = null,
        )
        val keptTs = mutableSetOf<Long>()
        for (bin in cleanBins) {
            for (t in skinTemp) {
                if (t.ts in bin.binStartTs until bin.binEndTs) keptTs.add(t.ts)
            }
        }
        val filtered = skinTemp.filter { it.ts in keptTs }
        val funnel = AnalyticsEngine.skinTempFunnel(listOf(session), hr, filtered, family)
        val mean = funnel.mean ?: return Result(null, null, true)
        val dev = if (baseline?.usable == true) Baselines.deviation(mean, baseline).delta else null
        return Result(mean, dev, false)
    }
}
