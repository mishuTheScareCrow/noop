package com.noop.analytics

import com.noop.data.GravitySample
import com.noop.data.HrSample
import com.noop.data.RrInterval
import kotlin.math.max

/** Normalize timestamped BLE batches: sort, dedupe, out-of-order, gap flags. DST-safe integer unix epochs. */
object StreamIntegrity {
    const val ALGO_VERSION = 1
    const val DEFAULT_GAP_MULTIPLIER = 3.0
    const val DEFAULT_MIN_GAP_SEC = 5
    const val DEFAULT_MAX_GAP_LOOKBACK_SEC = 300.0

    data class NormalizedSeries<T>(val samples: List<T>, val flags: List<StreamSampleFlags>)

    fun normalizeTimestamps(
        timestamps: List<Int>,
        gapMultiplier: Double = DEFAULT_GAP_MULTIPLIER,
        minGapSec: Int = DEFAULT_MIN_GAP_SEC,
    ): NormalizedSeries<Int> {
        if (timestamps.isEmpty()) return NormalizedSeries(emptyList(), emptyList())
        val sorted = timestamps.withIndex().sortedWith(compareBy({ it.value }, { it.index }))
        val outTs = mutableListOf<Int>()
        val flags = mutableListOf<StreamSampleFlags>()
        val seenTs = mutableSetOf<Int>()
        var lastAcceptedTs: Int? = null
        val medianGap = medianPositiveGap(sorted.map { it.value })
        for (item in sorted) {
            if (item.value in seenTs) {
                flags.add(StreamSampleFlags(isDuplicate = true))
                continue
            }
            seenTs.add(item.value)
            var f = StreamSampleFlags()
            lastAcceptedTs?.let { prev ->
                if (item.value < prev) f = f.copy(isOutOfOrder = true)
                val gap = (item.value - prev).toDouble()
                val threshold = max(minGapSec.toDouble(), gapMultiplier * medianGap)
                if (gap > threshold) f = f.copy(hasGapBefore = true, isOutOfOrder = f.isOutOfOrder)
            }
            outTs.add(item.value)
            flags.add(f)
            lastAcceptedTs = item.value
        }
        return NormalizedSeries(outTs, flags)
    }

    fun normalizeHRSamples(
        hr: List<HrSample>,
        gapMultiplier: Double = DEFAULT_GAP_MULTIPLIER,
        minGapSec: Int = DEFAULT_MIN_GAP_SEC,
    ): NormalizedSeries<HrSample> {
        val sorted = hr.sortedWith(compareBy({ it.ts }, { it.bpm }))
        return normalizeSamples(sorted, { it.ts.toInt() }, gapMultiplier, minGapSec)
    }

    fun normalizeGravitySamples(
        grav: List<GravitySample>,
        gapMultiplier: Double = DEFAULT_GAP_MULTIPLIER,
        minGapSec: Int = DEFAULT_MIN_GAP_SEC,
    ): NormalizedSeries<GravitySample> {
        val sorted = grav.sortedWith(compareBy({ it.ts }, { it.x }, { it.y }, { it.z }))
        return normalizeSamples(sorted, { it.ts.toInt() }, gapMultiplier, minGapSec)
    }

    fun normalizeRRIntervals(
        rr: List<RrInterval>,
        gapMultiplier: Double = DEFAULT_GAP_MULTIPLIER,
        minGapSec: Int = DEFAULT_MIN_GAP_SEC,
    ): NormalizedSeries<RrInterval> {
        val sorted = rr.sortedWith(compareBy({ it.ts }, { it.rrMs }))
        val out = mutableListOf<RrInterval>()
        val flags = mutableListOf<StreamSampleFlags>()
        val seen = mutableSetOf<String>()
        var lastTs: Int? = null
        val medianGap = medianPositiveGap(sorted.map { it.ts.toInt() })
        for (sample in sorted) {
            val key = "${sample.ts}-${sample.rrMs}"
            if (key in seen) {
                flags.add(StreamSampleFlags(isDuplicate = true))
                continue
            }
            seen.add(key)
            val t = sample.ts.toInt()
            var f = StreamSampleFlags()
            lastTs?.let { prev ->
                if (t < prev) f = f.copy(isOutOfOrder = true)
                val gap = (t - prev).toDouble()
                val threshold = max(minGapSec.toDouble(), gapMultiplier * medianGap)
                if (gap > threshold) f = f.copy(hasGapBefore = true, isOutOfOrder = f.isOutOfOrder)
            }
            out.add(sample)
            flags.add(f)
            lastTs = t
        }
        return NormalizedSeries(out, flags)
    }

    private fun <T> normalizeSamples(
        sorted: List<T>,
        ts: (T) -> Int,
        gapMultiplier: Double,
        minGapSec: Int,
    ): NormalizedSeries<T> {
        if (sorted.isEmpty()) return NormalizedSeries(emptyList(), emptyList())
        val out = mutableListOf<T>()
        val flags = mutableListOf<StreamSampleFlags>()
        val seenTs = mutableSetOf<Int>()
        var lastTs: Int? = null
        val medianGap = medianPositiveGap(sorted.map(ts))
        for (sample in sorted) {
            val t = ts(sample)
            if (t in seenTs) {
                flags.add(StreamSampleFlags(isDuplicate = true))
                continue
            }
            seenTs.add(t)
            var f = StreamSampleFlags()
            lastTs?.let { prev ->
                if (t < prev) f = f.copy(isOutOfOrder = true)
                val gap = (t - prev).toDouble()
                val threshold = max(minGapSec.toDouble(), gapMultiplier * medianGap)
                if (gap > threshold) f = f.copy(hasGapBefore = true, isOutOfOrder = f.isOutOfOrder)
            }
            out.add(sample)
            flags.add(f)
            lastTs = t
        }
        return NormalizedSeries(out, flags)
    }

    fun medianPositiveGap(times: List<Int>, maxGapLookbackSec: Double = DEFAULT_MAX_GAP_LOOKBACK_SEC): Double {
        if (times.size < 2) return 1.0
        val sorted = times.sorted()
        val gaps = mutableListOf<Double>()
        for (i in 0 until sorted.size - 1) {
            val g = (sorted[i + 1] - sorted[i]).toDouble()
            if (g > 0 && g < maxGapLookbackSec) gaps.add(g)
        }
        if (gaps.isEmpty()) return 1.0
        gaps.sort()
        return max(gaps[gaps.size / 2], 1.0)
    }
}
