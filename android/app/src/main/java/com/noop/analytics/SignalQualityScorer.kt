package com.noop.analytics

import kotlin.math.max
import kotlin.math.min

object SignalQualityScorer {
    const val ALGO_VERSION = 1

    fun clamp01(x: Double): Double = min(1.0, max(0.0, x))

    fun hrCoverage(hrTimestamps: List<Int>, windowStart: Int, windowEnd: Int, epochSec: Int): Double {
        val unique = hrTimestamps.filter { it in windowStart until windowEnd }.toSet()
        return clamp01(unique.size.toDouble() / max(epochSec, 1))
    }

    fun rrCoverage(rrTimestamps: List<Int>, windowStart: Int, windowEnd: Int, epochSec: Int): Double {
        val beats = rrTimestamps.count { it in windowStart until windowEnd }
        return clamp01(beats.toDouble() / max(epochSec, 1))
    }

    fun combinedCoverage(
        hrTimestamps: List<Int>,
        rrTimestamps: List<Int>,
        windowStart: Int,
        windowEnd: Int,
        epochSec: Int,
    ): Double {
        val hr = hrCoverage(hrTimestamps, windowStart, windowEnd, epochSec)
        if (rrTimestamps.isEmpty()) return hr
        val rr = rrCoverage(rrTimestamps, windowStart, windowEnd, epochSec)
        return clamp01(0.5 * hr + 0.5 * rr)
    }

    fun motionQualityFactor(state: MotionState, stillFraction: Double): Double = when (state) {
        MotionState.STILL -> clamp01(stillFraction)
        MotionState.MOVING -> 0.0
        MotionState.UNKNOWN -> 0.5
    }

    fun qualityScore(
        coverage: Double,
        artifactRatio: Double,
        motionState: MotionState,
        stillFraction: Double,
        config: SignalQualityConfig,
    ): Double {
        val wSum = config.coverageWeight + config.artifactWeight + config.motionWeight
        if (wSum <= 0) return 0.0
        val wc = config.coverageWeight / wSum
        val wa = config.artifactWeight / wSum
        val wm = config.motionWeight / wSum
        val mot = motionQualityFactor(motionState, stillFraction)
        return clamp01(wc * coverage + wa * (1 - clamp01(artifactRatio)) + wm * mot)
    }
}
