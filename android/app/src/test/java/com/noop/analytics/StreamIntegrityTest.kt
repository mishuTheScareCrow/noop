package com.noop.analytics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class StreamIntegrityTest {

    @Test
    fun normalizeTimestamps_flagsGap() {
        val norm = StreamIntegrity.normalizeTimestamps(listOf(100, 101, 102, 122))
        assertEquals(listOf(100, 101, 102, 122), norm.samples)
        assertTrue(norm.flags.last().hasGapBefore)
    }

    @Test
    fun medianPositiveGap_oneSecond() {
        assertEquals(1.0, StreamIntegrity.medianPositiveGap(listOf(0, 1, 2, 3)), 1e-9)
    }
}
