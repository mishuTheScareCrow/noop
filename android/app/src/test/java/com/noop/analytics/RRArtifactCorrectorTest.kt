package com.noop.analytics

import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class RRArtifactCorrectorTest {

    @Test
    fun correct_rejectsEctopicSpike() {
        val rr = MutableList(30) { 800.0 }
        rr[15] = 1600.0
        val res = RRArtifactCorrector.correct(rr)
        assertNotEquals(RRBeatLabel.NORMAL, res.inputLabels[15])
        assertTrue((res.correctedRR.maxOrNull() ?: 0.0) < 1200.0)
    }

    @Test
    fun syntheticDetection_meetsRecallFloor() {
        val baseline = 800.0
        val rr = MutableList(220) { baseline }
        listOf(40, 90, 140).forEach { rr[it] = baseline * 0.55 }
        listOf(60, 120).forEach { rr[it] = baseline * 2.05 }
        rr[170] = baseline * 0.48
        rr[171] = baseline * 0.48
        val det = RRArtifactCorrector.detect(rr)
        val predicted = det.allArtifactIndices
        val truth = setOf(40, 90, 140, 60, 120, 170, 171)
        val tp = truth.intersect(predicted).size
        val rec = tp.toDouble() / truth.size
        assertTrue("recall=$rec predicted=$predicted", rec >= 0.75)
    }
}
