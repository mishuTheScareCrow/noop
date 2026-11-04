package com.noop.analytics

import android.content.Context
import com.noop.data.GravitySample
import com.noop.data.HrSample
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/** Training-load shadow pipeline version (recompute when bumped). */
object TrainingLoadAlgo {
    const val ALGO_VERSION = 1
}

enum class TrimpMethodPreference(val rawValue: String) {
    EDWARDS("edwards"),
    BANISTER("banister"),
    ;

    val strainScorerMethod: StrainScorer.Method
        get() = when (this) {
            EDWARDS -> StrainScorer.Method.EDWARDS
            BANISTER -> StrainScorer.Method.BANISTER
        }

    companion object {
        fun fromRaw(raw: String?): TrimpMethodPreference? =
            entries.firstOrNull { it.rawValue == raw }
    }
}

/** Persisted adaptive HRmax state (per device, SharedPreferences JSON). */
data class AdaptiveHRMaxState(
    val smoothedObservedBpm: Double = 0.0,
    val pendingPeakBpm: Double? = null,
    val pendingPeakDay: String? = null,
    val lastUpdatedDay: String? = null,
    val nUpdates: Int = 0,
)

object AdaptiveHRMaxStateStore {
    private const val PREFS = "noop_prefs"

    fun key(deviceId: String): String = "noopAdaptiveHrMaxState.$deviceId"

    fun load(context: Context, deviceId: String): AdaptiveHRMaxState {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(key(deviceId), null) ?: return AdaptiveHRMaxState()
        return decode(raw) ?: AdaptiveHRMaxState()
    }

    fun save(context: Context, state: AdaptiveHRMaxState, deviceId: String) {
        val json = encode(state)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(key(deviceId), json)
            .apply()
    }

    internal fun encode(state: AdaptiveHRMaxState): String {
        val o = JSONObject()
        o.put("smoothedObservedBpm", state.smoothedObservedBpm)
        state.pendingPeakBpm?.let { o.put("pendingPeakBpm", it) }
        state.pendingPeakDay?.let { o.put("pendingPeakDay", it) }
        state.lastUpdatedDay?.let { o.put("lastUpdatedDay", it) }
        o.put("nUpdates", state.nUpdates)
        return o.toString()
    }

    internal fun decode(json: String): AdaptiveHRMaxState? = try {
        val o = JSONObject(json)
        AdaptiveHRMaxState(
            smoothedObservedBpm = o.optDouble("smoothedObservedBpm", 0.0),
            pendingPeakBpm = if (o.has("pendingPeakBpm") && !o.isNull("pendingPeakBpm")) {
                o.getDouble("pendingPeakBpm")
            } else null,
            pendingPeakDay = if (o.has("pendingPeakDay") && !o.isNull("pendingPeakDay")) {
                o.getString("pendingPeakDay")
            } else null,
            lastUpdatedDay = if (o.has("lastUpdatedDay") && !o.isNull("lastUpdatedDay")) {
                o.getString("lastUpdatedDay")
            } else null,
            nUpdates = o.optInt("nUpdates", 0),
        )
    } catch (_: Throwable) {
        null
    }
}

object TrimpMethodPrefs {
    const val KEY = "noopTrimpMethod"
    private const val PREFS = "noop_prefs"

    fun preference(context: Context): TrimpMethodPreference {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
        return TrimpMethodPreference.fromRaw(raw) ?: TrimpMethodPreference.EDWARDS
    }

    fun setPreference(context: Context, value: TrimpMethodPreference) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY, value.rawValue)
            .apply()
    }
}

data class WorkoutLoadContribution(
    val start: Long,
    val end: Long,
    val trimpShare: Double,
    val strainShare: Double,
    val zoneMinutes: List<Double>,
    val hrr1Bpm: Double?,
    val hrr2Bpm: Double?,
    val avgHr: Double,
    val peakHr: Int,
)

data class EffortLoadBreakdown(
    val hrMaxUsed: Double,
    val hrMaxSource: String,
    val trimpMethod: String,
    val trimp: Double,
    val strain100: Double,
    val strain21: Double,
    val zoneMinutes: List<Double>,
    val workouts: List<WorkoutLoadContribution>,
    val ctl: Double?,
    val atl: Double?,
    val tsb: Double?,
    val acwrEwma: Double?,
    val hrr1Median: Double?,
    val hrr2Median: Double?,
    val muscularLoadExperimental: Double?,
    val muscularLoadQuality: Double?,
    val liveStrain100: Double?,
    val deltaVsLive: Double?,
)

data class TrainingLoadDayResult(
    val day: String,
    val trimp: Double,
    val strain100: Double,
    val strain21: Double,
    val trimpMethod: String,
    val hrMaxUsed: Double,
    val hrMaxSource: String,
    val ctl: Double?,
    val atl: Double?,
    val tsb: Double?,
    val acwrEwma: Double?,
    val hrr1Median: Double?,
    val hrr2Median: Double?,
    val muscularLoadExperimental: Double?,
    val aggregateQuality: Double,
    val breakdown: EffortLoadBreakdown,
    val algoVersion: Int,
    val hrMaxState: AdaptiveHRMaxState,
    val loadState: BanisterFitnessFatigue.LoadState,
)

data class TrainingLoadShadowComparison(
    val day: String,
    val lines: List<String>,
    val result: TrainingLoadDayResult?,
    val exportJSON: String,
)

/**
 * Banister impulse–response training load (CTL / ATL / TSB) on daily TRIMP.
 *
 * Discrete EWMA with τ_a = 7 d (acute) and τ_c = 42 d (chronic). References: Banister 1991;
 * standard sports-science CTL/ATL/TSB usage (informational only).
 */
object BanisterFitnessFatigue {
    const val tauAcuteDays: Double = 7.0
    const val tauChronicDays: Double = 42.0
    const val minChronicDays: Int = 14
    const val ctlEpsilon: Double = 1e-6

    data class LoadState(
        var atl: Double = 0.0,
        var ctl: Double = 0.0,
        var daysSeen: Int = 0,
    ) {
        val tsb: Double get() = ctl - atl
        val acwrEwma: Double?
            get() = if (daysSeen >= minChronicDays && ctl > ctlEpsilon) atl / ctl else null
    }

    data class DayLoad(
        val day: String,
        val trimp: Double,
        val atl: Double,
        val ctl: Double,
        val tsb: Double,
        val acwrEwma: Double?,
    )

    private val kAcute: Double get() = 1.0 - exp(-1.0 / tauAcuteDays)
    private val kChronic: Double get() = 1.0 - exp(-1.0 / tauChronicDays)

    fun step(state: LoadState, trimp: Double): LoadState {
        val s = LoadState(state.atl, state.ctl, state.daysSeen)
        s.atl = s.atl + (trimp - s.atl) * kAcute
        s.ctl = s.ctl + (trimp - s.ctl) * kChronic
        s.daysSeen += 1
        return s
    }

    fun reduce(
        days: List<Pair<String, Double>>,
        initial: LoadState = LoadState(),
    ): Pair<List<DayLoad>, LoadState> {
        var state = initial
        val out = ArrayList<DayLoad>(days.size)
        for ((day, trimp) in days) {
            state = step(state, trimp)
            out.add(
                DayLoad(
                    day = day,
                    trimp = trimp,
                    atl = state.atl,
                    ctl = state.ctl,
                    tsb = state.tsb,
                    acwrEwma = state.acwrEwma,
                ),
            )
        }
        return out to state
    }
}

/**
 * Adaptive HRmax for training-load shadow: Tanaka floor + sustained-peak updates.
 *
 * Tanaka 2001: HRmax = 208 − 0.7×age. Peak updates use a NOOP operational definition
 * (30 s rolling mean HR during ≥50% HRR activity for ≥60 s), not a single published formula.
 */
object AdaptiveHRMaxEstimator {
    const val hardMaxBpm: Double = 220.0
    const val tanakaMarginBpm: Double = 25.0
    const val sustainedWindowSec: Int = 30
    const val minQualifyingSec: Int = 60
    const val qualifyingHRRFraction: Double = 0.50
    /** Upward EWMA half-life for accepted peaks (days). */
    const val peakHalfLifeDays: Double = 90.0

    data class EffectiveHRMax(val bpm: Double, val source: String)

    fun effectiveHRmax(age: Double, overrideBpm: Int, state: AdaptiveHRMaxState): EffectiveHRMax {
        if (overrideBpm > 0) {
            return EffectiveHRMax(overrideBpm.toDouble(), "override")
        }
        val tanaka = StrainScorer.tanakaHRmax(age)
        val observed = state.smoothedObservedBpm
        if (observed > tanaka + 0.5) {
            return EffectiveHRMax(max(tanaka, observed), "observed")
        }
        return EffectiveHRMax(tanaka, "tanaka")
    }

    fun foldDay(
        state: AdaptiveHRMaxState,
        day: String,
        hr: List<HrSample>,
        restingHR: Double,
        tanakaBpm: Double,
    ): AdaptiveHRMaxState {
        val candidate = sustainedPeakBpm(
            hr = hr,
            restingHR = restingHR,
            hrMaxGuess = max(tanakaBpm, state.smoothedObservedBpm),
        ) ?: return state
        if (candidate > hardMaxBpm) return state
        if (candidate > tanakaBpm + tanakaMarginBpm) {
            if (state.pendingPeakBpm == null || state.pendingPeakDay == day) {
                return state.copy(pendingPeakBpm = candidate, pendingPeakDay = day)
            }
            if (state.pendingPeakBpm != null &&
                kotlin.math.abs(state.pendingPeakBpm - candidate) <= 3 &&
                state.pendingPeakDay != day
            ) {
                return acceptPeak(
                    state,
                    peak = (state.pendingPeakBpm + candidate) / 2.0,
                    day = day,
                    tanakaBpm = tanakaBpm,
                )
            }
            return state.copy(pendingPeakBpm = candidate, pendingPeakDay = day)
        }
        if (candidate > state.smoothedObservedBpm + 0.5 && candidate <= tanakaBpm + tanakaMarginBpm) {
            return acceptPeak(state, peak = candidate, day = day, tanakaBpm = tanakaBpm)
        }
        return state
    }

    private fun acceptPeak(
        state: AdaptiveHRMaxState,
        peak: Double,
        day: String,
        tanakaBpm: Double,
    ): AdaptiveHRMaxState {
        val floor = tanakaBpm
        val target = max(floor, peak)
        val alpha = 1.0 - exp(-ln(2.0) / peakHalfLifeDays)
        val prev = max(state.smoothedObservedBpm, floor)
        val next = prev + alpha * (target - prev)
        return state.copy(
            smoothedObservedBpm = next,
            pendingPeakBpm = null,
            pendingPeakDay = null,
            lastUpdatedDay = day,
            nUpdates = state.nUpdates + 1,
        )
    }

    /** Max 30 s rolling-mean HR during contiguous ≥50% HRR segments totaling ≥60 s. */
    internal fun sustainedPeakBpm(hr: List<HrSample>, restingHR: Double, hrMaxGuess: Double): Double? {
        val sorted = hr.sortedBy { it.ts }
        if (sorted.size < 2 || hrMaxGuess <= restingHR) return null
        val reserve = hrMaxGuess - restingHR
        val threshold = restingHR + qualifyingHRRFraction * reserve

        var best = 0.0
        var runStart: Long? = null
        var runSamples = ArrayList<HrSample>()

        fun flushRun() {
            val start = runStart ?: return
            if (runSamples.isEmpty()) return
            val endTs = runSamples.last().ts
            if (endTs - start >= minQualifyingSec) {
                rollingMeanPeak(runSamples, sustainedWindowSec)?.let { peak ->
                    best = max(best, peak)
                }
            }
            runStart = null
            runSamples = ArrayList()
        }

        for (s in sorted) {
            if (s.bpm.toDouble() >= threshold) {
                if (runStart == null) runStart = s.ts
                runSamples.add(s)
            } else {
                flushRun()
            }
        }
        flushRun()
        return if (best > 0) best else null
    }

    internal fun rollingMeanPeak(samples: List<HrSample>, windowSec: Int): Double? {
        if (samples.isEmpty()) return null
        var best = 0.0
        var j = 0
        for (i in samples.indices) {
            while (j < i && samples[i].ts - samples[j].ts > windowSec) j++
            val slice = samples.subList(j, i + 1)
            val mean = slice.sumOf { it.bpm.toDouble() } / slice.size
            best = max(best, mean)
        }
        return best
    }
}

/**
 * Post-exercise heart-rate recovery at 1 and 2 minutes after bout peak.
 *
 * Standard HRR drop (peak − HR at +60s / +120s). Sparse strap cadence may yield nil.
 * Informational only — not diagnostic.
 */
object PostExerciseHRR {
    const val maxGapSec: Int = 30

    data class BoutHRR(
        val start: Long,
        val end: Long,
        val peakHr: Int,
        val hrr1Bpm: Double?,
        val hrr2Bpm: Double?,
    )

    fun measure(boutStart: Long, boutEnd: Long, hr: List<HrSample>): BoutHRR {
        val window = hr.filter { it.ts >= boutStart && it.ts <= boutEnd + 180 }.sortedBy { it.ts }
        val bout = window.filter { it.ts >= boutStart && it.ts <= boutEnd }
        val peak = bout.maxOfOrNull { it.bpm } ?: window.firstOrNull()?.bpm ?: 0
        val peakTs = bout.maxByOrNull { it.bpm }?.ts ?: boutEnd
        val hr60 = interpolatedBpm(window, peakTs + 60)
        val hr120 = interpolatedBpm(window, peakTs + 120)
        val h1 = hr60?.let { (peak - it).toDouble() }
        val h2 = hr120?.let { (peak - it).toDouble() }
        return BoutHRR(boutStart, boutEnd, peak, h1, h2)
    }

    fun median(values: List<Double>): Double? {
        val v = values.sorted()
        if (v.isEmpty()) return null
        val m = v.size / 2
        return if (v.size % 2 == 1) v[m] else (v[m - 1] + v[m]) / 2.0
    }

    internal fun interpolatedBpm(hr: List<HrSample>, targetTs: Long): Int? {
        if (hr.isEmpty()) return null
        hr.firstOrNull { it.ts == targetTs }?.let { return it.bpm }
        val hi = hr.indexOfFirst { it.ts >= targetTs }
        if (hi < 0) return hr.lastOrNull()?.bpm
        if (hi == 0) return hr[0].bpm
        val lo = hi - 1
        val t0 = hr[lo].ts
        val t1 = hr[hi].ts
        if (targetTs - t0 > maxGapSec || t1 - targetTs > maxGapSec) return null
        if (t1 == t0) return hr[lo].bpm
        val f = (targetTs - t0).toDouble() / (t1 - t0).toDouble()
        return (hr[lo].bpm.toDouble() + f * (hr[hi].bpm - hr[lo].bpm)).roundToInt()
    }
}

/**
 * Experimental muscular load from gravity-delta motion (not raw accelerometer).
 *
 * APPROXIMATE proxy for strength / low-HR effort. Flag-gated; does not change cardio strain in v1.
 */
object MuscularLoadExperimental {
    const val ALGO_VERSION = 1

    data class Result(val index: Double, val quality: Double)

    fun estimate(gravity: List<GravitySample>, boutStart: Long, boutEnd: Long): Result? {
        val grav = gravity.filter { it.ts >= boutStart && it.ts <= boutEnd }.sortedBy { it.ts }
        if (grav.size < 4) return null
        val deltas = MotionGating.gravityDeltas(grav)
        val sortedD = deltas.sorted()
        val floor = sortedD[sortedD.size / 2]
        val threshold = max(floor * 2.5, MotionGating.DEFAULT_STILL_THRESHOLD_G * 3.0)
        var motionSec = 0.0
        for (i in 1 until grav.size) {
            if (deltas[i] > threshold) {
                motionSec += max(1.0, (grav[i].ts - grav[i - 1].ts).toDouble())
            }
        }
        val durationMin = max(1.0, (boutEnd - boutStart).toDouble() / 60.0)
        val density = motionSec / (durationMin * 60.0)
        val index = min(100.0, roundToPlaces(density * 120.0 * durationMin / 60.0, 1))
        val quality = min(1.0, grav.size / 120.0)
        return Result(index, quality)
    }

    fun dayIndex(from bouts: List<Result>): Pair<Double?, Double?> {
        if (bouts.isEmpty()) return null to null
        val w = bouts.sumOf { it.quality }
        if (w <= 0) return null to null
        val idx = bouts.sumOf { it.index * it.quality } / w
        return roundToPlaces(idx, 1) to min(1.0, w / bouts.size)
    }

    private fun roundToPlaces(value: Double, places: Int): Double {
        val p = 10.0.pow(places.toDouble())
        return (value * p).roundToLong() / p
    }
}

/** One-day training-load bundle for shadow persistence. */
object TrainingLoadComputer {

    data class Input(
        val day: String,
        val hr: List<HrSample>,
        val gravity: List<GravitySample>,
        val profile: UserProfile,
        val restingHR: Double,
        val hrMaxOverride: Int,
        var hrMaxState: AdaptiveHRMaxState,
        val trimpMethod: TrimpMethodPreference,
        val muscularLoadEnabled: Boolean,
        var loadState: BanisterFitnessFatigue.LoadState,
        val liveStrain100: Double?,
        val workouts: List<ExerciseSession>,
    )

    fun compute(input: Input): TrainingLoadDayResult? {
        val tanaka = StrainScorer.tanakaHRmax(input.profile.age)
        val hrState = AdaptiveHRMaxEstimator.foldDay(
            state = input.hrMaxState,
            day = input.day,
            hr = input.hr,
            restingHR = input.restingHR,
            tanakaBpm = tanaka,
        )
        val eff = AdaptiveHRMaxEstimator.effectiveHRmax(
            age = input.profile.age,
            overrideBpm = input.hrMaxOverride,
            state = hrState,
        )

        val detail = StrainScorer.computeDetail(
            input.hr,
            maxHR = eff.bpm,
            restingHR = input.restingHR,
            method = input.trimpMethod.strainScorerMethod,
            sex = input.profile.sex,
        ) ?: return null

        var loadState = input.loadState
        loadState = BanisterFitnessFatigue.step(loadState, detail.trimp)

        val workoutRows = ArrayList<WorkoutLoadContribution>()
        val hrr1s = ArrayList<Double>()
        val hrr2s = ArrayList<Double>()
        val muscularBouts = ArrayList<MuscularLoadExperimental.Result>()

        for (w in input.workouts) {
            val seg = input.hr.filter { it.ts >= w.start && it.ts <= w.end }
            val wDetail = StrainScorer.computeDetail(
                seg,
                maxHR = eff.bpm,
                restingHR = input.restingHR,
                method = input.trimpMethod.strainScorerMethod,
                sex = input.profile.sex,
            )
            val share = if (detail.trimp > 0) (wDetail?.trimp ?: 0.0) / detail.trimp else 0.0
            val sShare = if (detail.strain100 > 0) (wDetail?.strain100 ?: 0.0) / detail.strain100 else 0.0
            val hrr = PostExerciseHRR.measure(w.start, w.end, input.hr)
            hrr.hrr1Bpm?.let { hrr1s.add(it) }
            hrr.hrr2Bpm?.let { hrr2s.add(it) }
            if (input.muscularLoadEnabled) {
                MuscularLoadExperimental.estimate(input.gravity, w.start, w.end)?.let { muscularBouts.add(it) }
            }
            workoutRows.add(
                WorkoutLoadContribution(
                    start = w.start,
                    end = w.end,
                    trimpShare = share,
                    strainShare = sShare,
                    zoneMinutes = wDetail?.zoneMinutes ?: emptyList(),
                    hrr1Bpm = hrr.hrr1Bpm,
                    hrr2Bpm = hrr.hrr2Bpm,
                    avgHr = w.avgHR,
                    peakHr = w.peakHR,
                ),
            )
        }

        val (muscIdx, muscQ) = if (input.muscularLoadEnabled) {
            MuscularLoadExperimental.dayIndex(muscularBouts)
        } else {
            null to null
        }

        val delta = input.liveStrain100?.let { detail.strain100 - it }
        val breakdown = EffortLoadBreakdown(
            hrMaxUsed = eff.bpm,
            hrMaxSource = eff.source,
            trimpMethod = input.trimpMethod.rawValue,
            trimp = detail.trimp,
            strain100 = detail.strain100,
            strain21 = detail.strain21,
            zoneMinutes = detail.zoneMinutes,
            workouts = workoutRows,
            ctl = loadState.ctl,
            atl = loadState.atl,
            tsb = loadState.tsb,
            acwrEwma = loadState.acwrEwma,
            hrr1Median = PostExerciseHRR.median(hrr1s),
            hrr2Median = PostExerciseHRR.median(hrr2s),
            muscularLoadExperimental = muscIdx,
            muscularLoadQuality = muscQ,
            liveStrain100 = input.liveStrain100,
            deltaVsLive = delta,
        )

        val quality = if (detail.scorable) {
            min(1.0, detail.sampleCount.toDouble() / StrainScorer.minReadings.toDouble())
        } else {
            0.3
        }

        return TrainingLoadDayResult(
            day = input.day,
            trimp = detail.trimp,
            strain100 = detail.strain100,
            strain21 = detail.strain21,
            trimpMethod = input.trimpMethod.rawValue,
            hrMaxUsed = eff.bpm,
            hrMaxSource = eff.source,
            ctl = loadState.ctl,
            atl = loadState.atl,
            tsb = loadState.tsb,
            acwrEwma = loadState.acwrEwma,
            hrr1Median = breakdown.hrr1Median,
            hrr2Median = breakdown.hrr2Median,
            muscularLoadExperimental = muscIdx,
            aggregateQuality = quality,
            breakdown = breakdown,
            algoVersion = TrainingLoadAlgo.ALGO_VERSION,
            hrMaxState = hrState,
            loadState = loadState,
        )
    }
}

/** Ordered Effort / training-load explainability rows (mirror ChargeDrivers honesty rules). */
data class EffortDriver(val label: String, val valueText: String, val detail: String)

object EffortDrivers {
    fun fromBreakdown(b: EffortLoadBreakdown): List<EffortDriver> {
        val rows = ArrayList<EffortDriver>()
        rows.add(
            EffortDriver(
                label = "Cardiovascular load",
                valueText = String.format(Locale.US, "%.1f / 21", b.strain21),
                detail = "TRIMP ${b.trimp.roundToInt()} via ${b.trimpMethod} · HRmax ${b.hrMaxUsed.toInt()} bpm (${b.hrMaxSource})",
            ),
        )

        val z45 = if (b.zoneMinutes.size > 4) b.zoneMinutes[4] + b.zoneMinutes[5] else 0.0
        if (z45 > 0.5) {
            rows.add(
                EffortDriver(
                    label = "Time in zones 4–5",
                    valueText = String.format(Locale.US, "%.0f min", z45),
                    detail = "Higher heart-rate reserve minutes drive most of today's load.",
                ),
            )
        }

        b.workouts.maxByOrNull { it.trimpShare }?.let { top ->
            if (top.trimpShare > 0.05) {
                val durMin = max(1, ((top.end - top.start) / 60).toInt())
                rows.add(
                    EffortDriver(
                        label = "Top workout",
                        valueText = String.format(Locale.US, "%d min · %.0f%% of load", durMin, top.trimpShare * 100),
                        detail = String.format(Locale.US, "Avg HR %.0f bpm, peak %d bpm.", top.avgHr, top.peakHr),
                    ),
                )
            }
        }

        b.tsb?.let { tsb ->
            rows.add(
                EffortDriver(
                    label = "Training balance (TSB)",
                    valueText = String.format(Locale.US, "%+.0f", tsb),
                    detail = "Chronic minus acute load (Banister EWMA). Informational trend only.",
                ),
            )
        }

        b.acwrEwma?.let { acwr ->
            rows.add(
                EffortDriver(
                    label = "Acute:chronic load (EWMA)",
                    valueText = String.format(Locale.US, "%.2f", acwr),
                    detail = "Distinct from the simple 7d/28d strain ratio on the readiness card.",
                ),
            )
        }

        b.hrr1Median?.let { h1 ->
            val detailText = b.hrr2Median?.let {
                String.format(Locale.US, "−%.0f bpm at 2 min median across workouts.", it)
            } ?: "Median 1-minute drop after workouts (approximate)."
            rows.add(
                EffortDriver(
                    label = "Heart-rate recovery",
                    valueText = String.format(Locale.US, "−%.0f bpm at 1 min", h1),
                    detail = detailText,
                ),
            )
        }

        if (b.muscularLoadExperimental != null && b.muscularLoadQuality != null && b.muscularLoadQuality > 0.2) {
            rows.add(
                EffortDriver(
                    label = "Muscular load (experimental)",
                    valueText = String.format(Locale.US, "%.0f", b.muscularLoadExperimental),
                    detail = "Gravity-motion proxy — not true accelerometer load.",
                ),
            )
        }

        if (b.liveStrain100 != null && b.deltaVsLive != null) {
            rows.add(
                EffortDriver(
                    label = "Vs live Effort",
                    valueText = String.format(Locale.US, "%+.1f pts", b.deltaVsLive),
                    detail = String.format(
                        Locale.US,
                        "Shadow %.1f vs live %.1f on 0–100 axis.",
                        b.strain100,
                        b.liveStrain100,
                    ),
                ),
            )
        }
        return rows
    }
}

object TrainingLoadShadowExporter {
    fun json(day: String, result: TrainingLoadDayResult): String {
        val payload = JSONObject()
        payload.put("algoVersion", result.algoVersion)
        payload.put("day", day)
        payload.put("breakdown", breakdownToJson(result.breakdown))
        return payload.toString()
    }

    private fun breakdownToJson(b: EffortLoadBreakdown): JSONObject {
        val o = JSONObject()
        o.put("hrMaxUsed", b.hrMaxUsed)
        o.put("hrMaxSource", b.hrMaxSource)
        o.put("trimpMethod", b.trimpMethod)
        o.put("trimp", b.trimp)
        o.put("strain100", b.strain100)
        o.put("strain21", b.strain21)
        o.put("zoneMinutes", JSONArray(b.zoneMinutes))
        o.put("workouts", JSONArray(b.workouts.map { workoutToJson(it) }))
        b.ctl?.let { o.put("ctl", it) }
        b.atl?.let { o.put("atl", it) }
        b.tsb?.let { o.put("tsb", it) }
        b.acwrEwma?.let { o.put("acwrEwma", it) }
        b.hrr1Median?.let { o.put("hrr1Median", it) }
        b.hrr2Median?.let { o.put("hrr2Median", it) }
        b.muscularLoadExperimental?.let { o.put("muscularLoadExperimental", it) }
        b.muscularLoadQuality?.let { o.put("muscularLoadQuality", it) }
        b.liveStrain100?.let { o.put("liveStrain100", it) }
        b.deltaVsLive?.let { o.put("deltaVsLive", it) }
        return o
    }

    private fun workoutToJson(w: WorkoutLoadContribution): JSONObject {
        val o = JSONObject()
        o.put("start", w.start)
        o.put("end", w.end)
        o.put("trimpShare", w.trimpShare)
        o.put("strainShare", w.strainShare)
        o.put("zoneMinutes", JSONArray(w.zoneMinutes))
        w.hrr1Bpm?.let { o.put("hrr1Bpm", it) }
        w.hrr2Bpm?.let { o.put("hrr2Bpm", it) }
        o.put("avgHr", w.avgHr)
        o.put("peakHr", w.peakHr)
        return o
    }
}

object TrainingLoadShadow {

    fun run(
        day: String,
        hr: List<HrSample>,
        gravity: List<GravitySample>,
        profile: UserProfile,
        restingHR: Double,
        hrMaxOverride: Int,
        hrMaxState: AdaptiveHRMaxState,
        loadState: BanisterFitnessFatigue.LoadState,
        trimpMethod: TrimpMethodPreference,
        muscularLoadEnabled: Boolean,
        liveStrain100: Double?,
        workouts: List<ExerciseSession>,
    ): TrainingLoadShadowComparison {
        val input = TrainingLoadComputer.Input(
            day = day,
            hr = hr,
            gravity = gravity,
            profile = profile,
            restingHR = restingHR,
            hrMaxOverride = hrMaxOverride,
            hrMaxState = hrMaxState,
            trimpMethod = trimpMethod,
            muscularLoadEnabled = muscularLoadEnabled,
            loadState = loadState,
            liveStrain100 = liveStrain100,
            workouts = workouts,
        )
        val result = TrainingLoadComputer.compute(input)
        if (result == null) {
            val lines = listOf("[training-load] day=$day insufficient HR / invalid HRR")
            return TrainingLoadShadowComparison(day, lines, null, "{}")
        }
        val lines = ArrayList<String>()
        lines.add(
            "[training-load] day=$day shadowStrain21=${
                String.format(Locale.US, "%.1f", result.strain21)
            } trimp=${String.format(Locale.US, "%.0f", result.trimp)} hrmax=${result.hrMaxUsed.toInt()} (${result.hrMaxSource})",
        )
        if (liveStrain100 != null) {
            lines.add(
                "[training-load] liveStrain100=${String.format(Locale.US, "%.1f", liveStrain100)} " +
                    "delta=${String.format(Locale.US, "%+.1f", result.strain100 - liveStrain100)}",
            )
        }
        result.acwrEwma?.let { acwr ->
            lines.add(
                "[training-load] CTL=${String.format(Locale.US, "%.0f", result.ctl ?: 0.0)} " +
                    "ATL=${String.format(Locale.US, "%.0f", result.atl ?: 0.0)} " +
                    "TSB=${String.format(Locale.US, "%+.0f", result.tsb ?: 0.0)} " +
                    "ACWR=${String.format(Locale.US, "%.2f", acwr)}",
            )
        }
        val export = TrainingLoadShadowExporter.json(day, result)
        return TrainingLoadShadowComparison(day, lines, result, export)
    }
}
