package com.noop.analytics

import com.noop.data.GravitySample
import com.noop.data.HrSample
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

object SleepWakeActigraphyAlgo {
    const val ALGO_VERSION = 1
    const val EPOCH_SEC = 30.0
}

enum class SleepWakeFusionRule { INTERSECTION }

data class SleepWakeActigraphyConfig(
    val fusion: SleepWakeFusionRule = SleepWakeFusionRule.INTERSECTION,
    val minSleepMin: Int = SleepStager.minSleepMin,
    val maxGapMin: Int = SleepStager.maxGapMin,
    val applyHrConfirm: Boolean = true,
)

data class SleepWakeMetrics(
    val tibSec: Double,
    val tstSec: Double,
    val solSec: Double,
    val wasoSec: Double,
    val efficiency: Double,
) {
    val tibMin get() = tibSec / 60.0
    val tstMin get() = tstSec / 60.0
}

data class SleepWakeSession(
    val start: Long,
    val end: Long,
    val isMain: Boolean,
    val isNap: Boolean,
    val metrics: SleepWakeMetrics,
)

data class SleepWakeActigraphyResult(val sessions: List<SleepWakeSession>)

data class SleepWakeShadowComparison(
    val day: String,
    val liveSessionCount: Int,
    val shadowSessionCount: Int,
    val shadowSessions: List<SleepWakeSession>,
    val lines: List<String>,
    val exportJSON: String,
)

/** Stage A shadow sleep/wake from gravity-derived actigraphy. Swift twin: SleepWakeActigraphy.swift */
object SleepWakeActigraphy {

    data class ActivityEpochGrid(
        val start: Double,
        val end: Double,
        val edges: List<Double>,
        val counts: List<Double>,
    ) {
        val nEpochs get() = counts.size
    }

    fun rescaleCounts(counts: List<Double>): List<Double> =
        counts.map { min(it / SleepStager.ckCountDivisor, SleepStager.ckCountClip) }

    fun coleKripke(rescaled: List<Double>): List<Boolean> {
        val n = rescaled.size
        return List(n) { i ->
            var si = 0.0
            for ((k, w) in SleepStager.ckWeights.withIndex()) {
                val j = i - SleepStager.ckBack + k
                val a = if (j in 0 until n) rescaled[j] else 0.0
                si += w * a
            }
            si *= SleepStager.ckScale
            si < 1.0
        }
    }

    fun fuseSleepEpochs(ck: List<Boolean>, sadeh: List<Boolean>): List<Boolean> {
        val n = min(ck.size, sadeh.size)
        return List(n) { ck[it] && sadeh[it] }
    }

    fun buildActivityGrid(gravity: List<GravitySample>, rangeStart: Long, rangeEnd: Long): ActivityEpochGrid {
        val grav = gravity.filter { it.ts in rangeStart..rangeEnd }.sortedBy { it.ts }
        if (grav.size < 2) {
            return ActivityEpochGrid(rangeStart.toDouble(), rangeEnd.toDouble(), listOf(rangeStart.toDouble()), emptyList())
        }
        val start = rangeStart.toDouble()
        val end = max(rangeEnd.toDouble(), grav.last().ts.toDouble())
        val deltas = SleepStager.gravityDeltas(grav)
        val times = grav.map { it.ts }
        val nEpochs = max(1, kotlin.math.ceil((end - start) / SleepWakeActigraphyAlgo.EPOCH_SEC).toInt())
        val edges = (0..nEpochs).map { start + it * SleepWakeActigraphyAlgo.EPOCH_SEC }.toMutableList()
        edges[nEpochs] = max(edges[nEpochs], end)
        val counts = DoubleArray(nEpochs)
        fun idx(ts: Long): Int? {
            val t = ts.toDouble()
            if (t < start || t >= end) return if (t == end) nEpochs - 1 else null
            return min(((t - start) / SleepWakeActigraphyAlgo.EPOCH_SEC).toInt(), nEpochs - 1)
        }
        for ((t, d) in times.zip(deltas)) {
            val i = idx(t) ?: continue
            counts[i] += d
        }
        return ActivityEpochGrid(start, end, edges, counts.toList())
    }

    private fun sadehMinuteSleep(activityPerMin: List<Double>, minuteOfDay: List<Double>): List<Boolean> {
        if (activityPerMin.isEmpty()) return emptyList()
        val out = mutableListOf<Boolean>()
        var prevSleep = false
        var prev2Sleep = false
        for (i in activityPerMin.indices) {
            val lnAct = ln(max(activityPerMin[i], 0.0) + 1.0)
            val t = minuteOfDay[i]
            val sinT = sin(2.0 * Math.PI * t / 1440.0)
            val cosT = cos(2.0 * Math.PI * t / 1440.0)
            val s = if (prevSleep) 1.0 else 0.0
            val s2 = if (prev2Sleep) 1.0 else 0.0
            val score = 7.601 - 0.679 * lnAct + 0.015 * sinT + 0.008 * cosT -
                1.864 * s + 20.536 * lnAct * s - 5.519 * lnAct * s2
            val sleep = score >= 0
            out.add(sleep)
            prev2Sleep = prevSleep
            prevSleep = sleep
        }
        return out
    }

    private fun minuteOfDay(unixSec: Double, tzOffsetSeconds: Int): Double {
        val local = unixSec + tzOffsetSeconds
        var mod = local % 86400.0
        if (mod < 0) mod += 86400.0
        return mod / 60.0
    }

    private fun sadehPer30sEpoch(grid: ActivityEpochGrid, tzOffsetSeconds: Int): List<Boolean> {
        if (grid.nEpochs == 0) return emptyList()
        val minActs = mutableListOf<Double>()
        val minTimes = mutableListOf<Double>()
        var i = 0
        while (i < grid.nEpochs) {
            minActs.add(grid.counts[i] + grid.counts.getOrElse(i + 1) { 0.0 })
            val mid = grid.edges[i] + SleepWakeActigraphyAlgo.EPOCH_SEC / 2.0
            minTimes.add(minuteOfDay(mid, tzOffsetSeconds))
            i += 2
        }
        val minFlags = sadehMinuteSleep(minActs, minTimes)
        return List(grid.nEpochs) { e -> minFlags.getOrElse(e / 2) { false } }
    }

    fun metrics(forBout start: Long, end: Long, sleepFlags: List<Boolean>, edges: List<Double>): SleepWakeMetrics {
        val tib = max(end - start, 0).toDouble()
        if (tib <= 0 || sleepFlags.isEmpty()) {
            return SleepWakeMetrics(tib, 0.0, 0.0, 0.0, 0.0)
        }
        var firstSleepIdx: Int? = null
        var lastSleepIdx: Int? = null
        for (i in sleepFlags.indices) {
            if (edges[i + 1] <= start || edges[i] >= end) continue
            if (sleepFlags[i]) {
                if (firstSleepIdx == null) firstSleepIdx = i
                lastSleepIdx = i
            }
        }
        var tst = 0.0
        var waso = 0.0
        var sol = 0.0
        for (i in sleepFlags.indices) {
            if (edges[i + 1] <= start || edges[i] >= end) continue
            val segStart = max(edges[i], start.toDouble())
            val segEnd = min(edges[i + 1], end.toDouble())
            val dur = max(segEnd - segStart, 0.0)
            if (sleepFlags[i]) tst += dur
            else if (firstSleepIdx != null && lastSleepIdx != null && i in firstSleepIdx..lastSleepIdx) waso += dur
        }
        firstSleepIdx?.let { sol = max(edges[it] - start, 0.0) }
        val eff = if (tib > 0) (tst / tib).coerceIn(0.0, 1.0) else 0.0
        return SleepWakeMetrics(tib, tst, sol, waso, eff)
    }

    fun detectSessions(
        gravity: List<GravitySample>,
        hr: List<HrSample> = emptyList(),
        rangeStart: Long,
        rangeEnd: Long,
        tzOffsetSeconds: Int = 0,
        habitualMidsleepSec: Int? = null,
        config: SleepWakeActigraphyConfig = SleepWakeActigraphyConfig(),
    ): SleepWakeActigraphyResult {
        val grid = buildActivityGrid(gravity, rangeStart, rangeEnd)
        if (grid.nEpochs == 0) return SleepWakeActigraphyResult(emptyList())
        val ck = coleKripke(rescaleCounts(grid.counts))
        val sd = sadehPer30sEpoch(grid, tzOffsetSeconds)
        val fused = fuseSleepEpochs(ck, sd)
        val maxGapSec = config.maxGapMin * 60
        var bouts = contiguousSleepBouts(fused, grid.edges, maxGapSec)
        val minSec = config.minSleepMin * 60
        bouts = bouts.filter { it.second - it.first >= minSec }
        if (config.applyHrConfirm) {
            val baseline = SleepStager.hrBaseline(hr.sortedBy { it.ts })
            bouts = bouts.filter { (s, e) ->
                SleepStager.confirmSleepWithHR(SleepStager.Period("sleep", s, e), hr, baseline)
            }
        }
        val blocks = bouts.map { SleepStageTotals.NightBlock(it.first, it.second) }
        val mainIdx = SleepStageTotals.mainNightIndex(
            blocks, tzOffsetSeconds.toLong(), habitualMidsleepSec?.toLong(),
        ) ?: 0
        val sessions = bouts.mapIndexed { idx, (s, e) ->
            val m = metrics(s, e, fused, grid.edges)
            SleepWakeSession(s, e, idx == mainIdx, idx != mainIdx, m)
        }
        return SleepWakeActigraphyResult(sessions)
    }

    private fun contiguousSleepBouts(
        sleepFlags: List<Boolean>,
        edges: List<Double>,
        maxGapSec: Int,
    ): List<Pair<Long, Long>> {
        if (sleepFlags.isEmpty()) return emptyList()
        val bouts = mutableListOf<Pair<Long, Long>>()
        var runStart: Long? = null
        var lastSleepEdge: Double? = null
        for (i in sleepFlags.indices) {
            if (sleepFlags[i]) {
                if (runStart == null) runStart = edges[i].roundToInt().toLong()
                lastSleepEdge = edges[i + 1]
            } else if (runStart != null && lastSleepEdge != null) {
                if (edges[i] - lastSleepEdge!! > maxGapSec) {
                    bouts.add(runStart!! to lastSleepEdge!!.roundToInt().toLong())
                    runStart = null
                    lastSleepEdge = null
                }
            }
        }
        if (runStart != null && lastSleepEdge != null) {
            bouts.add(runStart!! to lastSleepEdge!!.roundToInt().toLong())
        }
        return bouts
    }
}

object SleepWakeShadowExporter {
    /** JSON payload for `tools/sleep/validate_sleep_wake.py` (one JSONL line per day). */
    fun json(day: String, sessions: List<SleepWakeSession>): String {
        val rows = JSONArray()
        for (s in sessions) {
            rows.put(
                JSONObject()
                    .put("day", day)
                    .put("start", s.start)
                    .put("end", s.end)
                    .put("isMain", s.isMain)
                    .put("isNap", s.isNap)
                    .put("tibMin", s.metrics.tibMin)
                    .put("tstMin", s.metrics.tstMin)
                    .put("solMin", s.metrics.solSec / 60.0)
                    .put("wasoMin", s.metrics.wasoSec / 60.0)
                    .put("efficiency", s.metrics.efficiency),
            )
        }
        return JSONObject()
            .put("algoVersion", SleepWakeActigraphyAlgo.ALGO_VERSION)
            .put("sessions", rows)
            .toString()
    }
}

object SleepWakeActigraphyShadow {
    fun run(
        day: String,
        gravity: List<GravitySample>,
        hr: List<HrSample>,
        rangeStart: Long,
        rangeEnd: Long,
        tzOffsetSeconds: Int,
        habitualMidsleepSec: Int? = null,
        liveSleepStarts: List<Pair<Long, Long>>,
        config: SleepWakeActigraphyConfig = SleepWakeActigraphyConfig(),
    ): SleepWakeShadowComparison {
        val shadow = SleepWakeActigraphy.detectSessions(
            gravity, hr, rangeStart, rangeEnd, tzOffsetSeconds, habitualMidsleepSec, config,
        )
        val lines = mutableListOf(
            "[sleep-wake-a] day=$day liveSessions=${liveSleepStarts.size} shadowSessions=${shadow.sessions.size}",
        )
        shadow.sessions.forEachIndexed { i, s ->
            lines.add(
                "[sleep-wake-a] shadow[$i] main=${if (s.isMain) "Y" else "N"} nap=${if (s.isNap) "Y" else "N"} " +
                    "start=${s.start} end=${s.end} tstMin=${"%.1f".format(s.metrics.tstMin)} tibMin=${"%.1f".format(s.metrics.tibMin)}",
            )
        }
        liveSleepStarts.forEachIndexed { i, (s, e) ->
            lines.add("[sleep-wake-a] live[$i] start=$s end=$e")
        }
        val exportJSON = SleepWakeShadowExporter.json(day, shadow.sessions)
        return SleepWakeShadowComparison(
            day, liveSleepStarts.size, shadow.sessions.size, shadow.sessions, lines, exportJSON,
        )
    }
}
