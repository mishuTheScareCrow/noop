package com.noop.analytics

import com.noop.data.HrSample
import com.noop.data.RrInterval
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class NightlyPhysiologyComputerTest {

    private val t0 = 1_700_000_000L

    private fun stillQualityWindows(from: Long, to: Long): List<SignalQualityWindow> {
        val out = mutableListOf<SignalQualityWindow>()
        var w = signalQualityWindowStart(from)
        while (w < to) {
            out.add(
                SignalQualityWindow(
                    windowStartTs = w,
                    quality = 0.9,
                    artifactRatio = 0.05,
                    coverage = 0.95,
                    motionState = MotionState.STILL,
                    nRrInput = 20,
                    nRrArtifact = 1,
                ),
            )
            w += 30
        }
        return out
    }

    private fun poorQualityWindows(from: Long, to: Long): List<SignalQualityWindow> {
        val out = mutableListOf<SignalQualityWindow>()
        var w = signalQualityWindowStart(from)
        while (w < to) {
            out.add(
                SignalQualityWindow(
                    windowStartTs = w,
                    quality = 0.2,
                    artifactRatio = 0.5,
                    coverage = 0.3,
                    motionState = MotionState.MOVING,
                    nRrInput = 5,
                    nRrArtifact = 3,
                ),
            )
            w += 30
        }
        return out
    }

    @Test
    fun restingHrMinOfCleanBins() {
        val start = t0
        val end = t0 + 3600
        val hr = (0 until 3600).map { i ->
            val bpm = if (i / 300 == 2) 48 else 60
            HrSample("dev", start + i, bpm)
        }
        val rr = (0 until 3000).map { RRInterval("dev", start + it, 800) }
        val input = NightlyPhysiologyInput(
            day = "2023-11-15",
            nightStartTs = start,
            nightEndTs = end,
            hr = hr,
            rr = rr,
            qualityWindows = stillQualityWindows(start, end),
        )
        val result = NightlyPhysiologyComputer.compute(input)
        assertEquals(RestingHrMethod.MIN_ROLLING_5M, result.restingHrMethod)
        assertEquals(48, result.restingHrBpm)
        assertFalse(result.suppressed contains SuppressedMetrics.RESTING_HR)
    }

    @Test
    fun metricsSuppressedWhenQualityLow() {
        val start = t0
        val end = t0 + 3600
        val hr = (0 until 3600).map { HrSample("dev", start + it, 60) }
        val rr = (0 until 3000).map { RRInterval("dev", start + it, 800) }
        val input = NightlyPhysiologyInput(
            day = "2023-11-15",
            nightStartTs = start,
            nightEndTs = end,
            hr = hr,
            rr = rr,
            qualityWindows = poorQualityWindows(start, end),
        )
        val result = NightlyPhysiologyComputer.compute(input)
        assertEquals(0, result.nCleanBins)
        assertTrue(result.suppressed contains SuppressedMetrics.RESTING_HR)
        assertTrue(result.suppressed contains SuppressedMetrics.HRV)
        assertNull(result.lnRmssd)
        assertNull(result.restingHrBpm)
    }
}
