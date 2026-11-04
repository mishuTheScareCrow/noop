package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ActivityEnergyTest {

    @Test
    fun syntheticWalkingPeaks() {
        val mag = ActivityPedometer.syntheticMagnitudeSeries(1.8, 60.0, 25.0)
        val r = ActivityPedometer.detectPeaks(mag, 25.0, 60.0)
        assertNotNull(r)
        assertTrue(r!!.first > 90)
        assertNotNull(r.second)
        assertEquals(108.0, r.second!!, 12.0)
    }

    @Test
    fun uthVo2Baseline() {
        val v = Vo2maxEstimator.UTH_FACTOR * (190.0 / 60.0)
        val r = Vo2maxEstimator.estimate(190.0, 60.0, 30.0, "male", 5.0, emptyList())
        assertEquals(v, r.vo2max!!, 0.01)
    }
}
