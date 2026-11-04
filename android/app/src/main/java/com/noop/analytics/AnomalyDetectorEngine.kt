package com.noop.analytics

import kotlin.math.max
import kotlin.math.sqrt

/** Swift-parity twin of AnomalyDetectorEngine.swift (Mahalanobis + CUSUM). */
object AnomalyDetectorEngine {
    const val ALGO_VERSION = 1
    const val historyWindow = 35
    const val minHistoryNights = 14
    const val distanceThreshold = 2.5
    const val minDeviatingFeatures = 2
    const val featureZThreshold = 2.0
    const val cusumK = 0.5
    const val cusumH = 4.0

    data class NightZ(
        val restingHR: Double? = null,
        val rmssd: Double? = null,
        val skinTemp: Double? = null,
        val respiration: Double? = null,
    ) {
        fun asFeatures() = IllnessDistance.FeatureVector(restingHR, rmssd, skinTemp, respiration)
    }

    data class Result(
        val active: Boolean,
        val mahalanobisD: Double,
        val cusumValue: Double,
        val quality: Double,
        val suppressedByConfounders: Boolean,
    )

    fun evaluate(
        today: NightZ,
        history: List<NightZ>,
        priorCusum: Double,
        context: IllnessSignalEngine.Context,
    ): Result {
        if (!context.baselineTrusted) {
            return Result(false, 0.0, 0.0, 0.0, false)
        }
        val corr = rollingCorrelation(history)
        val dist = IllnessDistance.evaluate(today.asFeatures(), corr)
        val cusum = max(0.0, priorCusum + dist.distance - cusumK)
        val instant = dist.distance > distanceThreshold && dist.deviatingFeatures >= minDeviatingFeatures
        var active = instant || cusum >= cusumH
        var suppressed = false
        if (active && contextHasConfounder(context)) {
            suppressed = true
            active = false
        }
        if (context.alreadyUnwell) active = false
        val quality = if (dist.distance <= 0) 0.0 else {
            val histFactor = minOf(1.0, history.size.toDouble() / historyWindow)
            val corrFactor = if (corr == null) 0.6 else 1.0
            minOf(1.0, histFactor * corrFactor * minOf(1.0, dist.distance / 4.0))
        }
        return Result(active, dist.distance, cusum, quality, suppressed)
    }

    private fun rollingCorrelation(history: List<NightZ>): Array<DoubleArray>? {
        val vecs = history.mapNotNull { n ->
            val r = n.restingHR ?: return@mapNotNull null
            val h = n.rmssd ?: return@mapNotNull null
            val s = n.skinTemp ?: return@mapNotNull null
            val p = n.respiration ?: return@mapNotNull null
            doubleArrayOf(r, h, s, p)
        }
        if (vecs.size < minHistoryNights) return null
        val k = 4
        val mean = DoubleArray(k)
        for (v in vecs) for (i in 0 until k) mean[i] += v[i]
        for (i in 0 until k) mean[i] /= vecs.size
        val cov = Array(k) { DoubleArray(k) }
        for (v in vecs) {
            for (i in 0 until k) {
                val di = v[i] - mean[i]
                for (j in 0 until k) cov[i][j] += di * (v[j] - mean[j])
            }
        }
        val n = vecs.size.toDouble()
        for (i in 0 until k) for (j in 0 until k) cov[i][j] /= max(1.0, n - 1)
        val corr = Array(k) { DoubleArray(k) }
        for (i in 0 until k) {
            val si = sqrt(max(1e-12, cov[i][i]))
            for (j in 0 until k) {
                val sj = sqrt(max(1e-12, cov[j][j]))
                corr[i][j] = cov[i][j] / (si * sj)
            }
        }
        return corr
    }

    private fun contextHasConfounder(ctx: IllnessSignalEngine.Context): Boolean =
        ctx.alcohol || ctx.stress || ctx.sauna || ctx.hardOrLateWorkout || ctx.travelPhaseJump
}
