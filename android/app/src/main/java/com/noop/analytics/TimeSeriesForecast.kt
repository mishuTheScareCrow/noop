package com.noop.analytics

import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** One-step ARIMA(1,0,1)-style estimate — mirror of Swift [TimeSeriesForecast]. */
object TimeSeriesForecast {
    const val ALGO_VERSION = "ts-forecast-arima101-v1"
    const val minHistoryDays = 21
    const val fitWindowDays = 60

    data class Estimate(
        val point: Double,
        val low: Double,
        val high: Double,
        val horizonDays: Int,
        val historyDays: Int,
        val quality: Double,
        val isEstimate: Boolean = true,
        val algoVersion: String = ALGO_VERSION,
    )

    fun oneStep(valuesByDay: Map<String, Double>, horizonDays: Int = 1): Estimate? {
        val sorted = valuesByDay.keys.sorted().mapNotNull { d ->
            val v = valuesByDay[d] ?: return@mapNotNull null
            if (!v.isFinite()) return@mapNotNull null
            v
        }
        if (sorted.size < minHistoryDays) return null
        val y = sorted.takeLast(fitWindowDays)
        val fit = fitARIMA101(y) ?: return null
        val (phi, theta, sigma) = fit
        val last = y.last()
        val prev = if (y.size >= 2) y[y.size - 2] else last
        val epsLast = last - phi * prev
        val forecast = phi * last + theta * epsLast
        val band = max(1.0, 1.96 * sigma)
        val q = min(1.0, y.size.toDouble() / fitWindowDays)
        return Estimate(forecast, forecast - band, forecast + band, horizonDays, y.size, q)
    }

    internal fun fitARIMA101(y: List<Double>): Triple<Double, Double, Double>? {
        if (y.size < minHistoryDays) return null
        var bestPhi = 0.5
        var bestTheta = 0.0
        var bestSSE = Double.MAX_VALUE
        var p = -0.95
        while (p <= 0.95) {
            var t = -0.95
            while (t <= 0.95) {
                val sse = arima101SSE(y, p, t)
                if (sse < bestSSE) {
                    bestSSE = sse
                    bestPhi = p
                    bestTheta = t
                }
                t += 0.1
            }
            p += 0.05
        }
        if (!bestSSE.isFinite() || bestSSE <= 0) return null
        val sigma = sqrt(bestSSE / max(1, y.size - 2))
        return Triple(bestPhi, bestTheta, sigma)
    }

    internal fun arima101SSE(y: List<Double>, phi: Double, theta: Double): Double {
        if (y.size < 2) return Double.MAX_VALUE
        var eps = 0.0
        var sse = 0.0
        for (t in 1 until y.size) {
            val pred = phi * y[t - 1] + theta * eps
            val err = y[t] - pred
            sse += err * err
            eps = err
        }
        return sse
    }
}
