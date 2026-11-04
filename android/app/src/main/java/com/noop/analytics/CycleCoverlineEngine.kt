package com.noop.analytics

/** Swift-parity twin of CycleCoverlineEngine.swift. */
object CycleCoverlineEngine {
    const val ALGO_VERSION = 1
    const val coverlineLowNights = 6
    const val coverlineLookback = 10
    const val coverlineOffsetC = 0.05
    const val consecutiveAbove = 3
    const val minNights = 10

    data class NightTemp(val day: String, val tempC: Double?)

    data class Result(
        val shiftDetected: Boolean,
        val coverlineC: Double?,
        val consecutiveAboveCount: Int,
        val quality: Double,
    )

    fun coverline(beforeIndex: Int, nights: List<NightTemp>): Double? {
        if (beforeIndex <= 0) return null
        val prior = nights.subList(0, beforeIndex).takeLast(coverlineLookback).mapNotNull { it.tempC }
        if (prior.size < minNights) return null
        val lows = prior.sorted().take(coverlineLowNights)
        if (lows.isEmpty()) return null
        return lows.average() - coverlineOffsetC
    }

    fun evaluate(nights: List<NightTemp>): Result {
        val lastIdx = nights.lastIndex
        if (lastIdx < 0) return Result(false, null, 0, 0.0)
        val line = coverline(lastIdx, nights) ?: return Result(false, null, 0, 0.2)
        var streak = 0
        for (i in lastIdx downTo maxOf(0, lastIdx - consecutiveAbove + 1)) {
            val t = nights[i].tempC
            if (t == null || t <= line) {
                streak = 0
                break
            }
            streak++
        }
        val shift = streak >= consecutiveAbove
        val usable = nights.mapNotNull { it.tempC }.size
        val quality = minOf(1.0, usable.toDouble() / maxOf(minNights, coverlineLookback))
        return Result(shift, line, streak, quality)
    }
}
