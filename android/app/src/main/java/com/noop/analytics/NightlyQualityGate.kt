package com.noop.analytics

import com.noop.data.HrSample

/** 5-minute bins over main sleep, gated by 30 s signal-quality epochs. Swift twin: NightlyQualityGate.swift */
object NightlyQualityGate {
    const val ALGO_VERSION = 1

    fun cleanBins(
        nightStart: Long,
        nightEnd: Long,
        hr: List<HrSample>,
        qualityWindows: List<SignalQualityWindow>,
        config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
    ): List<NightlyCleanBin> {
        if (nightEnd <= nightStart) return emptyList()
        val qualityByStart = qualityWindows.associateBy { it.windowStartTs }
        val epochSec = SignalQualityAlgo.DEFAULT_EPOCH_SEC
        val out = mutableListOf<NightlyCleanBin>()
        var binStart = (nightStart / NightlyPhysiologyAlgo.BIN_SEC) * NightlyPhysiologyAlgo.BIN_SEC
        while (binStart < nightEnd) {
            val binEnd = minOf(binStart + NightlyPhysiologyAlgo.BIN_SEC, nightEnd)
            if (binEnd > binStart &&
                isBinClean(binStart, binEnd, hr, qualityByStart, epochSec, config)
            ) {
                val qs = overlappingQualities(binStart, binEnd, epochSec, qualityByStart)
                val meanQ = if (qs.isEmpty()) 0.0 else qs.average()
                out.add(NightlyCleanBin(binStart, binEnd, meanQ))
            }
            binStart += NightlyPhysiologyAlgo.BIN_SEC
        }
        return out
    }

    fun aggregateQuality(bins: List<NightlyCleanBin>): Double =
        if (bins.isEmpty()) 0.0 else bins.map { it.meanQuality }.average()

    private fun isBinClean(
        binStart: Long,
        binEnd: Long,
        hr: List<HrSample>,
        qualityByStart: Map<Long, SignalQualityWindow>,
        epochSec: Int,
        config: NightlyPhysiologyConfig,
    ): Boolean {
        var wStart = signalQualityWindowStart(binStart, epochSec)
        val qualities = mutableListOf<Double>()
        while (wStart < binEnd) {
            val w = qualityByStart[wStart] ?: return false
            if (!w.isStillForPpgMetrics(config.minQuality)) return false
            qualities.add(w.quality)
            wStart += epochSec
        }
        if (qualities.isEmpty()) return false
        val hrSeconds = hr.filter { it.ts in binStart until binEnd }.map { it.ts }.toSet()
        val coverage = hrSeconds.size.toDouble() / maxOf(binEnd - binStart, 1).toDouble()
        return coverage >= config.minHrCoverageFrac
    }

    private fun overlappingQualities(
        binStart: Long,
        binEnd: Long,
        epochSec: Int,
        qualityByStart: Map<Long, SignalQualityWindow>,
    ): List<Double> {
        val qs = mutableListOf<Double>()
        var wStart = signalQualityWindowStart(binStart, epochSec)
        while (wStart < binEnd) {
            qualityByStart[wStart]?.let { qs.add(it.quality) }
            wStart += epochSec
        }
        return qs
    }
}
