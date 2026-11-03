package com.noop.analytics

import com.noop.data.GravitySample
import kotlin.math.sqrt

object MotionGating {
    const val ALGO_VERSION = 1
    const val DEFAULT_STILL_THRESHOLD_G = 0.015

    data class EpochMotion(
        val windowStartTs: Long,
        val motionState: MotionState,
        val stillFraction: Double,
        val nSamples: Int,
    )

    fun gravityDeltas(grav: List<GravitySample>): List<Double> {
        if (grav.isEmpty()) return emptyList()
        return grav.mapIndexed { i, r ->
            if (i == 0) 0.0 else {
                val p = grav[i - 1]
                val dx = p.x - r.x
                val dy = p.y - r.y
                val dz = p.z - r.z
                sqrt(dx * dx + dy * dy + dz * dz)
            }
        }
    }

    fun epochMotionStates(
        gravity: List<GravitySample>,
        rangeStart: Long,
        rangeEnd: Long,
        epochSec: Int = SignalQualityAlgo.DEFAULT_EPOCH_SEC,
        stillThresholdG: Double = DEFAULT_STILL_THRESHOLD_G,
    ): List<EpochMotion> {
        if (epochSec <= 0 || rangeEnd <= rangeStart) return emptyList()
        val sorted = gravity.sortedBy { it.ts }
        val deltas = gravityDeltas(sorted)
        val out = mutableListOf<EpochMotion>()
        var wStart = signalQualityWindowStart(rangeStart, epochSec)
        while (wStart < rangeEnd) {
            val wEnd = wStart + epochSec
            var n = 0
            var nStill = 0
            sorted.forEachIndexed { i, g ->
                if (g.ts in wStart until wEnd) {
                    n++
                    if (deltas[i] <= stillThresholdG) nStill++
                }
            }
            val (state, stillFrac) = when {
                n == 0 -> MotionState.UNKNOWN to 0.0
                else -> {
                    val frac = nStill.toDouble() / n
                    (if (frac >= 0.75) MotionState.STILL else MotionState.MOVING) to frac
                }
            }
            out.add(EpochMotion(wStart, state, stillFrac, n))
            wStart += epochSec
        }
        return out
    }
}
