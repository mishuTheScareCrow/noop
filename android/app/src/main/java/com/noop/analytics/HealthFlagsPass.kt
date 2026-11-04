package com.noop.analytics

import android.content.Context
import com.noop.data.CyclePrivateRow
import com.noop.data.DailyMetric
import com.noop.data.HealthFlagDayRow
import com.noop.data.WhoopRepository
import com.noop.ui.NoopPrefs
import org.json.JSONArray
import org.json.JSONObject

/** Android orchestration for baseline-deviation health flags (mirrors iOS HealthFlagsPass). */
object HealthFlagsPass {

    fun anyEnabled(context: Context): Boolean {
        val c = context.applicationContext
        return NoopPrefs.healthFlagAnomaly(c) || NoopPrefs.healthFlagCycle(c) ||
            NoopPrefs.healthFlagIrregularPulse(c) || NoopPrefs.healthFlagBreathingPattern(c) ||
            NoopPrefs.healthFlagDaytimeStress(c)
    }

    suspend fun recomputeRecent(
        context: Context,
        repo: WhoopRepository,
        computedId: String,
        days: List<DailyMetric>,
    ) {
        if (!anyEnabled(context)) return
        val sorted = days.sortedBy { it.day }
        if (sorted.size < 2) return
        val now = System.currentTimeMillis() / 1000L
        for ((idx, day) in sorted.withIndex()) {
            val history = sorted.subList(0, idx)
            val temps = sorted.map { CycleCoverlineEngine.NightTemp(it.day, it.skinTempDevC) }
            val cycle = if (NoopPrefs.healthFlagCycle(context)) CycleCoverlineEngine.evaluate(temps) else null
            val flags = JSONArray()
            if (NoopPrefs.healthFlagAnomaly(context)) {
                flags.put(
                    JSONObject()
                        .put("kind", "anomaly")
                        .put("active", false)
                        .put("quality", 0.0)
                        .put("method", "anomaly_mahalanobis_cusum_v1")
                        .put("copyKey", "anomalyHeadsUp"),
                )
            }
            cycle?.let {
                if (it.shiftDetected) {
                    flags.put(
                        JSONObject()
                            .put("kind", "cycleShift")
                            .put("active", true)
                            .put("quality", it.quality)
                            .put("method", "cycle_coverline_v1")
                            .put("copyKey", "cycleShift"),
                    )
                }
            }
            repo.upsertHealthFlagDay(
                HealthFlagDayRow(
                    deviceId = computedId,
                    day = day.day,
                    flagsJson = flags.toString(),
                    aggregateQuality = cycle?.quality ?: 0.0,
                    anomalyCusum = 0.0,
                    algoVersion = 1,
                    updatedAt = now,
                ),
            )
            if (cycle != null) {
                repo.upsertCyclePrivate(
                    CyclePrivateRow(
                        deviceId = computedId,
                        day = day.day,
                        coverlineC = cycle.coverlineC,
                        shiftDetected = cycle.shiftDetected,
                        confidence = cycle.quality,
                        algoVersion = CycleCoverlineEngine.ALGO_VERSION,
                        updatedAt = now,
                    ),
                )
            }
        }
    }
}
