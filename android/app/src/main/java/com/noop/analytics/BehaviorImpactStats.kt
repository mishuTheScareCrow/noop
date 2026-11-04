package com.noop.analytics

import kotlin.math.floor
import kotlin.math.min

/** Swift-parity twin of BehaviorImpactStats.swift */
object BehaviorImpactStats {
    const val ALGO_VERSION = 1
    const val minPairsPerGroupDisplay = 8
    const val bootstrapReplicates = 1000
    const val bootstrapSeed: Long = 0x4E4F_4F50_2026L

    data class DeltaCI(val low: Double, val high: Double, val level: Double = 0.95)
    data class SpearmanResult(val rho: Double, val n: Int)

    fun meetsDisplayGate(nWith: Int, nWithout: Int): Boolean =
        min(nWith, nWithout) >= minPairsPerGroupDisplay

    fun bootstrapDeltaCI(
        with: List<Double>,
        without: List<Double>,
        level: Double = 0.95,
        replicates: Int = bootstrapReplicates,
        seed: Long = bootstrapSeed,
    ): DeltaCI? {
        if (with.isEmpty() || without.isEmpty()) return null
        var rng = SplitMix64(seed)
        val samples = DoubleArray(replicates)
        for (r in 0 until replicates) {
            var sumW = 0.0
            repeat(with.size) { sumW += with[(rng.next() % with.size).toInt()] }
            var sumWo = 0.0
            repeat(without.size) { sumWo += without[(rng.next() % without.size).toInt()] }
            samples[r] = sumW / with.size - sumWo / without.size
        }
        samples.sort()
        val alpha = (1 - level) / 2
        val loIdx = floor(alpha * replicates).toInt().coerceAtLeast(0)
        val hiIdx = min(replicates - 1, kotlin.math.ceil((1 - alpha) * replicates).toInt() - 1)
        return DeltaCI(samples[loIdx], samples[hiIdx], level)
    }

    fun spearmanBehaviorOutcome(behaviorDays: Set<String>, outcomeByDay: Map<String, Double>): SpearmanResult? {
        if (outcomeByDay.size < 8) return null
        val xs = outcomeByDay.keys.sorted().map { if (it in behaviorDays) 1.0 else 0.0 }
        val ys = outcomeByDay.keys.sorted().map { outcomeByDay[it]!! }
        val rho = spearman(xs, ys) ?: return null
        return SpearmanResult(rho, xs.size)
    }

    fun spearman(x: List<Double>, y: List<Double>): Double? {
        if (x.size != y.size || x.size < 3) return null
        return pearson(ranks(x).zip(ranks(y)).map { it.first to it.second })?.r
    }

    private data class SimpleCorr(val r: Double, val n: Int)

    private fun pearson(xy: List<Pair<Double, Double>>): SimpleCorr? {
        val n = xy.size
        if (n < 3) return null
        val nD = n.toDouble()
        var sumX = 0.0
        var sumY = 0.0
        for (p in xy) {
            sumX += p.first
            sumY += p.second
        }
        val meanX = sumX / nD
        val meanY = sumY / nD
        var sxx = 0.0
        var syy = 0.0
        var sxy = 0.0
        for (p in xy) {
            val dx = p.first - meanX
            val dy = p.second - meanY
            sxx += dx * dx
            syy += dy * dy
            sxy += dx * dy
        }
        if (sxx <= 0.0 || syy <= 0.0) return null
        var r = sxy / (kotlin.math.sqrt(sxx) * kotlin.math.sqrt(syy))
        if (r > 1.0) r = 1.0
        if (r < -1.0) r = -1.0
        return SimpleCorr(r, n)
    }

    private fun ranks(v: List<Double>): List<Double> {
        val indexed = v.withIndex().sortedBy { it.value }
        val out = DoubleArray(v.size)
        var i = 0
        while (i < indexed.size) {
            var j = i
            while (j + 1 < indexed.size && indexed[j + 1].value == indexed[i].value) j++
            val avg = (i + j) / 2.0 + 1.0
            for (k in i..j) out[indexed[k].index] = avg
            i = j + 1
        }
        return out.toList()
    }

    private class SplitMix64(var state: Long) {
        init { state = state + 0x9E3779B97F4A7C15L }
        fun next(): Long {
            state += 0x9E3779B97F4A7C15L
            var z = state
            z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9L
            z = (z xor (z shr 27)) * 0x94D049BB133111EBL
            return z xor (z shr 31)
        }
    }
}
