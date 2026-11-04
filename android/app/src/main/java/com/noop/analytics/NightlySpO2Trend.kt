package com.noop.analytics

import com.noop.data.Spo2Sample

/** APPROXIMATE red/IR ratio trend (non-diagnostic). Swift twin: NightlySpO2Trend.swift */
object NightlySpO2Trend {
    const val ALGO_VERSION = 1
    const val RATIO_EPSILON = 1.0

    data class Result(
        val ratioMean: Double?,
        val ratioMin: Double?,
        val desatEvents: Int?,
        val suppressed: Boolean,
    )

    fun compute(
        cleanBins: List<NightlyCleanBin>,
        spo2: List<Spo2Sample>,
        nightStart: Long,
        nightEnd: Long,
        config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
    ): Result {
        val inNight = spo2.filter { it.ts in nightStart..nightEnd }
        if (inNight.isEmpty()) return Result(null, null, null, true)
        val ratios = mutableListOf<Pair<Int, Double>>()
        for (s in inNight) {
            if (cleanBins.none { s.ts in it.binStartTs until it.binEndTs }) continue
            ratios.add(s.ts.toInt() to s.red.toDouble() / maxOf(s.ir.toDouble(), RATIO_EPSILON))
        }
        if (ratios.isEmpty()) return Result(null, null, null, true)
        val values = ratios.map { it.second }
        val mean = values.average()
        val minV = values.minOrNull() ?: mean
        val threshold = mean * (1 - config.spo2DesatDropFrac)
        val events = countDesatEvents(ratios, threshold, config.spo2DesatMinSec)
        return Result(mean, minV, events, false)
    }

    internal fun countDesatEvents(
        ratios: List<Pair<Int, Double>>,
        threshold: Double,
        minDurationSec: Int,
    ): Int {
        var events = 0
        var runStart: Int? = null
        var lastTs: Int? = null
        for (item in ratios.sortedBy { it.first }) {
            if (item.second < threshold) {
                if (runStart == null) runStart = item.first
                lastTs = item.first
            } else if (runStart != null && lastTs != null) {
                if (lastTs - runStart + 1 >= minDurationSec) events++
                runStart = null
                lastTs = null
            }
        }
        if (runStart != null && lastTs != null && lastTs - runStart + 1 >= minDurationSec) events++
        return events
    }
}
