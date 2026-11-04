package com.noop.analytics

import kotlin.math.abs
import kotlin.math.min
import kotlin.math.sqrt
import java.time.LocalDate
import java.time.format.DateTimeFormatter

/**
 * Trend summaries over daily series — Kotlin mirror of [TrendSummaryEngine.swift].
 */
object TrendSummaryEngine {
    const val ALGO_VERSION = "trend-summary-v1"
    private val dayFmt: DateTimeFormatter = DateTimeFormatter.ISO_LOCAL_DATE

    data class WindowSummary(
        val windowDays: Int,
        val mean: Double,
        val median: Double,
        val slopePerDay: Double,
        val minDay: String,
        val minValue: Double,
        val maxDay: String,
        val maxValue: Double,
        val pctChangeVsPrior: Double?,
        val n: Int,
        val quality: Double,
    )

    data class WeekdayProfile(val meansByWeekday: Map<Int, Double>, val n: Int, val quality: Double)

    data class Result(val windows: List<WindowSummary>, val weekdayProfile: WeekdayProfile?, val algoVersion: String)

    fun summarize(valuesByDay: Map<String, Double>, windows: List<Int> = listOf(7, 30, 90)): Result {
        val sorted = valuesByDay.keys.sorted().mapNotNull { d ->
            val v = valuesByDay[d] ?: return@mapNotNull null
            if (!v.isFinite()) return@mapNotNull null
            d to v
        }
        val summaries = windows.mapNotNull { windowSummary(sorted, it) }
        return Result(summaries, weekdayProfile(sorted, 90), ALGO_VERSION)
    }

    internal fun windowSummary(sorted: List<Pair<String, Double>>, windowDays: Int): WindowSummary? {
        if (windowDays < 2) return null
        val tail = sorted.takeLast(windowDays)
        if (tail.size < 2) return null
        val vals = tail.map { it.second }
        val mean = vals.average()
        val median = median(vals)
        val slope = olsSlope(tail)
        val minPair = tail.minByOrNull { it.second }!!
        val maxPair = tail.maxByOrNull { it.second }!!
        val prior = sorted.dropLast(tail.size).takeLast(windowDays)
        val pct = if (prior.size == windowDays) {
            val pm = prior.map { it.second }.average()
            if (pm == 0.0 || !pm.isFinite()) null else ((mean - pm) / abs(pm)) * 100.0
        } else null
        val q = min(1.0, tail.size.toDouble() / windowDays)
        return WindowSummary(windowDays, mean, median, slope, minPair.first, minPair.second,
            maxPair.first, maxPair.second, pct, tail.size, q)
    }

    internal fun weekdayProfile(sorted: List<Pair<String, Double>>, maxDays: Int): WeekdayProfile? {
        val slice = sorted.takeLast(maxDays)
        if (slice.size < 7) return null
        val buckets = mutableMapOf<Int, MutableList<Double>>()
        for ((day, v) in slice) {
            val wd = isoWeekday(day) ?: continue
            buckets.getOrPut(wd) { mutableListOf() }.add(v)
        }
        if (buckets.size < 3) return null
        val means = buckets.mapValues { (_, xs) -> xs.average() }
        return WeekdayProfile(means, slice.size, min(1.0, slice.size.toDouble() / maxDays))
    }

    private fun median(xs: List<Double>): Double {
        val s = xs.sorted()
        val m = s.size / 2
        return if (s.size % 2 == 0) (s[m - 1] + s[m]) / 2.0 else s[m]
    }

    private fun olsSlope(pairs: List<Pair<String, Double>>): Double {
        val n = pairs.size.toDouble()
        if (n < 2) return 0.0
        val mx = (pairs.indices).map { it.toDouble() }.average()
        val my = pairs.map { it.second }.average()
        var num = 0.0
        var den = 0.0
        pairs.forEachIndexed { i, p ->
            val dx = i.toDouble() - mx
            num += dx * (p.second - my)
            den += dx * dx
        }
        return if (den > 0) num / den else 0.0
    }

    private fun isoWeekday(day: String): Int? =
        runCatching { LocalDate.parse(day, dayFmt).dayOfWeek.value }.getOrNull()
}
