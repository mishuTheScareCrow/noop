package com.noop.analytics

import com.noop.data.RespSample
import com.noop.data.RrInterval
import kotlin.math.sqrt

/** Fuse RSA and resp ADC with confidence weighting. Swift twin: NightlyRespRate.swift */
object NightlyRespRate {
    const val ALGO_VERSION = 1

    data class Result(val rateBpm: Double?, val confidence: Double?, val suppressed: Boolean)

    fun compute(
        cleanBins: List<NightlyCleanBin>,
        rr: List<RrInterval>,
        resp: List<RespSample>,
        config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
    ): Result {
        if (cleanBins.isEmpty()) return Result(null, null, true)
        val rsaRates = mutableListOf<Double>()
        val adcRates = mutableListOf<Double>()
        val weights = mutableListOf<Double>()
        for (bin in cleanBins) {
            val rsa = SleepStager.respRateFromRR(rr, bin.binStartTs, bin.binEndTs)
            if (rsa.isFinite()) {
                rsaRates.add(rsa)
                val nRr = rr.count { it.ts in bin.binStartTs until bin.binEndTs }
                weights.add(sqrt(maxOf(nRr, 1).toDouble()) * bin.meanQuality)
            }
            val raw = resp.filter { it.ts in bin.binStartTs until bin.binEndTs }
                .sortedBy { it.ts }
                .map { it.raw.toDouble() }
            if (raw.size >= 30) {
                val (rate, _) = SleepStager.respRateAndRRV(raw, 1.0)
                if (rate.isFinite()) adcRates.add(rate)
            }
        }
        val rsaMed = NightlyPhysiologyStats.median(rsaRates)
        val adcMed = NightlyPhysiologyStats.median(adcRates)
        val wRsa = if (rsaMed != null) {
            if (weights.isEmpty()) 1.0 else weights.average()
        } else 0.0
        val wAdc = if (adcMed != null) 1.0 else 0.0
        val wSum = wRsa + wAdc
        if (wSum <= 0) return Result(null, null, true)
        var fused = 0.0
        rsaMed?.let { fused += wRsa * it }
        adcMed?.let { fused += wAdc * it }
        fused /= wSum
        val clamped = fused.coerceIn(
            SleepStager.respPlausibleRangeBpm.start,
            SleepStager.respPlausibleRangeBpm.endInclusive,
        )
        val confidence = minOf(1.0, wSum / maxOf(cleanBins.size, 1).toDouble())
        return Result(clamped, confidence, false)
    }
}
