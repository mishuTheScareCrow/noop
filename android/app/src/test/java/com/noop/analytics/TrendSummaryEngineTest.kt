package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TrendSummaryEngineTest {
    @Test
    fun windowSlopePositiveOnRisingSeries() {
        val m = (1..14).associate { i ->
            String.format("2026-06-%02d", i) to i.toDouble()
        }
        val r = TrendSummaryEngine.summarize(m, listOf(7))
        assertEquals(1, r.windows.size)
        assertTrue(r.windows[0].slopePerDay > 0)
    }

    @Test
    fun forecastNeedsMinHistory() {
        val m = (1..10).associate { i ->
            String.format("2026-06-%02d", i) to 50.0
        }
        assertNull(TimeSeriesForecast.oneStep(m))
    }

    @Test
    fun forecastBand() {
        val m = (1..30).associate { i ->
            String.format("2026-05-%02d", i) to (60 + kotlin.math.sin(i / 3.0) * 5)
        }
        val est = TimeSeriesForecast.oneStep(m)
        assertNotNull(est)
        assertTrue(est!!.low < est.point && est.high > est.point)
    }
}
