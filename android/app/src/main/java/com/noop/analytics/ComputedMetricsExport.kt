package com.noop.analytics

/**
 * Rows for `computed_metrics.csv` — Kotlin mirror of Swift [ComputedMetricsExport].
 */
object ComputedMetricsExport {
    const val ALGO_VERSION = "computed-metrics-csv-v1"

    data class Row(
        val day: String,
        val metricKey: String,
        val value: Double,
        val quality: Double,
        val source: String,
        val algoVersion: String,
        val unit: String? = null,
    )

    fun rows(
        computedDays: List<com.noop.data.DailyMetric>,
        seriesByKey: Map<String, List<com.noop.data.MetricSeriesRow>>,
        includeCyclePrivate: Boolean,
    ): List<Row> {
        val src = "noop (APPROXIMATE)"
        val out = mutableListOf<Row>()
        for (d in computedDays) {
            append(out, d.day, "recovery", d.recovery?.toDouble(), "%", src)
            append(out, d.day, "strain", d.strain, null, src)
            append(out, d.day, "avg_hrv", d.avgHrv?.toDouble(), "ms", src)
            append(out, d.day, "resting_hr", d.restingHr?.toDouble(), "bpm", src)
            if (includeCyclePrivate) {
                append(out, d.day, "cycle_private_opt_in", 1.0, null, src)
            }
        }
        for ((key, points) in seriesByKey) {
            for (p in points) {
                out.add(
                    Row(
                        p.day,
                        "series:$key",
                        p.value,
                        1.0,
                        src,
                        ALGO_VERSION,
                        null,
                    ),
                )
            }
        }
        return out.sortedWith(compareBy({ it.day }, { it.metricKey }))
    }

    fun csv(rows: List<Row>): String {
        val lines = mutableListOf("day,metric_key,value,quality,source,algo_version,unit")
        for (r in rows) {
            lines.add(
                "${r.day},${csvField(r.metricKey)},${num(r.value)},${num(r.quality)}," +
                    "${csvField(r.source)},${csvField(r.algoVersion)},${r.unit?.let { csvField(it) } ?: ""}",
            )
        }
        return lines.joinToString("\n") + "\n"
    }

    private fun append(out: MutableList<Row>, day: String, key: String, v: Double?, unit: String?, source: String) {
        if (v == null || !v.isFinite()) return
        out.add(Row(day, key, v, 1.0, source, ALGO_VERSION, unit))
    }

    private fun num(v: Double): String =
        if (v == v.toLong().toDouble() && kotlin.math.abs(v) < 1e15) "${v.toLong()}" else String.format("%.4f", v)

    private fun csvField(s: String): String =
        if (',' in s || '"' in s) "\"${s.replace("\"", "\"\"")}\"" else s
}
