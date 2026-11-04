package com.noop.analytics

import com.noop.data.HrSample
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Mirrors StrandAnalytics TrainingLoadTests.swift — pure JVM, no Robolectric.
 */
class TrainingLoadTest {

    private fun hr(bpm: Int, n: Int, start: Long = 0L): List<HrSample> =
        (0 until n).map { HrSample(deviceId = "dev", ts = start + it, bpm = bpm) }

    @Test
    fun computeDetailZoneMinutesSumAndStrain21Scale() {
        val d = StrainScorer.computeDetail(hr(155, 600), maxHR = 190.0, restingHR = 60.0)
        assertNotNull(d)
        val zoneSum = d!!.zoneMinutes.sum()
        assertEquals(10.0, zoneSum, 0.2)
        assertEquals(d.strain100 * StrainScorer.strain21Scale, d.strain21, 0.02)
    }

    @Test
    fun restNearZeroTrimp() {
        val d = StrainScorer.computeDetail(hr(62, 600), maxHR = 190.0, restingHR = 60.0)
        assertNotNull(d)
        assertTrue(d!!.trimp < 5.0)
    }

    @Test
    fun steadyRunMonotonicWithDuration() {
        val short = StrainScorer.computeDetail(hr(170, 600), maxHR = 190.0, restingHR = 60.0)!!
        val long = StrainScorer.computeDetail(hr(170, 1200), maxHR = 190.0, restingHR = 60.0)!!
        assertTrue(long.trimp > short.trimp)
        assertTrue(long.strain100 > short.strain100)
    }

    @Test
    fun intervalsBeatSteadyMean() {
        val samples = ArrayList<HrSample>(600)
        for (i in 0 until 600) {
            val bpm = if ((i / 60) % 2 == 0) 175 else 130
            samples.add(HrSample("dev", i.toLong(), bpm))
        }
        val intervals = StrainScorer.computeDetail(samples, maxHR = 190.0, restingHR = 60.0)!!
        val steady = StrainScorer.computeDetail(hr(152, 600), maxHR = 190.0, restingHR = 60.0)!!
        assertTrue(intervals.trimp > steady.trimp)
    }

    @Test
    fun banisterFitnessFatigueReduce() {
        val days = (0 until 21).map { i ->
            val day = "2026-01-${String.format("%02d", i + 1)}"
            day to (i + 1) * 10.0
        }
        val (series, _) = BanisterFitnessFatigue.reduce(days)
        assertEquals(21, series.size)
        assertTrue(series.last().ctl > series.first().ctl)
    }

    @Test
    fun adaptiveHRMaxTanakaFloor() {
        val eff = AdaptiveHRMaxEstimator.effectiveHRmax(
            age = 30.0,
            overrideBpm = 0,
            state = AdaptiveHRMaxState(),
        )
        assertEquals(StrainScorer.tanakaHRmax(30.0), eff.bpm, 0.1)
        assertEquals("tanaka", eff.source)
    }

    @Test
    fun postExerciseHRR() {
        val samples = ArrayList<HrSample>()
        for (t in 0 until 300) samples.add(HrSample("dev", t.toLong(), 170))
        for (t in 300 until 420) samples.add(HrSample("dev", t.toLong(), 170 - (t - 300) / 3))
        val hrr = PostExerciseHRR.measure(0L, 299L, samples)
        assertNotNull(hrr.hrr1Bpm)
        assertTrue(hrr.hrr1Bpm!! > 0.0)
    }

    @Test
    fun effortDriversOmitsMissingHRR() {
        val b = EffortLoadBreakdown(
            hrMaxUsed = 187.0,
            hrMaxSource = "tanaka",
            trimpMethod = "edwards",
            trimp = 50.0,
            strain100 = 44.0,
            strain21 = 9.2,
            zoneMinutes = listOf(8.0, 1.0, 0.5, 0.0, 0.0, 0.0),
            workouts = emptyList(),
            ctl = 40.0,
            atl = 45.0,
            tsb = -5.0,
            acwrEwma = 1.1,
            hrr1Median = null,
            hrr2Median = null,
            muscularLoadExperimental = null,
            muscularLoadQuality = null,
            liveStrain100 = 40.0,
            deltaVsLive = 4.0,
        )
        val rows = EffortDrivers.fromBreakdown(b)
        assertFalse(rows.any { it.label.contains("recovery", ignoreCase = true) })
    }
}
