package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class SleepWakeActigraphyTest {

    @Test
    fun coleKripkeParityWithSleepStager() {
        val counts = List(20) { 0.0 }
        assertEquals(SleepWakeActigraphy.coleKripke(counts), SleepStager.coleKripke(counts))
    }

    @Test
    fun fusionIntersection() {
        val ck = listOf(true, true, false)
        val sd = listOf(true, false, true)
        assertEquals(listOf(true, false, false), SleepWakeActigraphy.fuseSleepEpochs(ck, sd))
    }

    @Test
    fun metricsSolWaso() {
        val edges = listOf(0.0, 30.0, 60.0, 90.0, 120.0)
        val flags = listOf(false, true, false, true)
        val m = SleepWakeActigraphy.metrics(0, 120, flags, edges)
        assertEquals(120.0, m.tibSec, 0.1)
        assertEquals(60.0, m.tstSec, 0.1)
        assertEquals(30.0, m.solSec, 0.1)
        assertEquals(30.0, m.wasoSec, 0.1)
    }
}
