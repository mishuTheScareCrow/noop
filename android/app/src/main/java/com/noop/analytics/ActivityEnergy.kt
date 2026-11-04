package com.noop.analytics

import com.noop.data.GravitySample
import com.noop.data.HrSample
import com.noop.data.StepSample
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Shadow activity/energy pipeline version. */
object ActivityEnergyAlgo {
    const val ALGO_VERSION = 1
}

enum class ActivitySport { walk, run, cycle, other }

data class DetectedActivityBout(
    val start: Long,
    val end: Long,
    val sport: ActivitySport,
    val sportConfidence: Double,
    val avgHR: Double,
    val peakHR: Int,
    val durationS: Double,
    val strain: Double?,
    val caloriesKcal: Double?,
    val cadenceSpm: Double?,
    val detectionMethod: String,
    val boundaryConfidence: Double,
    val algoVersion: Int,
)

data class ActivityDayResult(
    val day: String,
    val steps: Int?,
    val stepsSource: String,
    val stepsQuality: Double,
    val cadenceSpm: Double?,
    val cadenceQuality: Double,
    val activeKcalShadow: Double?,
    val bmrKcalShadow: Double?,
    val energyQuality: Double,
    val energyMethod: String,
    val vo2maxShadow: Double?,
    val vo2maxSource: String,
    val fitnessAgeShadow: Double?,
    val vo2Quality: Double,
    val workouts: List<DetectedActivityBout>,
    val aggregateQuality: Double,
    val algoVersion: Int,
)

object UserProfileCompleteness {
    const val BODY_METRICS_SAVED_KEY = "profile.bodyMetricsSaved"

    fun status(profile: UserProfile, bodyMetricsSaved: Boolean): Boolean {
        if (!bodyMetricsSaved) return false
        if (profile.age <= 0 || profile.weightKg <= 0 || profile.heightCm <= 0) return false
        val sx = profile.sex.lowercase()
        return sx == "male" || sx == "female" || sx == "nonbinary"
    }
}

/** Hybrid pedometer (Swift twin). */
object ActivityPedometer {
    const val ALGO_VERSION = 1
    const val MAX_MEDIAN_INTERVAL_S = 2.0
    const val MAX_CADENCE_SPM = 220.0
    const val PEAK_SIGMA_K = 1.35
    const val MAX_STEP_DELTA = 512

    fun sumWrapAwareCounter(samples: List<StepSample>, ticksPerStep: Double): Int? {
        val sorted = samples.sortedBy { it.ts }
        if (sorted.size < 2) return null
        var total = 0
        for (i in 1 until sorted.size) {
            val delta = (sorted[i].counter - sorted[i - 1].counter) and 0xFFFF
            if (delta in 1 until MAX_STEP_DELTA) total += delta
        }
        if (total <= 0) return null
        val scaled = (total.toDouble() / max(ticksPerStep, 0.5)).roundToInt()
        return if (scaled > 0) scaled else null
    }

    fun syntheticMagnitudeSeries(freqHz: Double, durationS: Double, fs: Double, noise: Double = 0.02): List<Double> {
        val n = (durationS * fs).toInt()
        return List(n) { i ->
            val t = i / fs
            1.0 + 0.15 * sin(2 * PI * freqHz * t) + noise * sin(i * 1.7)
        }
    }

    fun detectPeaks(magnitudes: List<Double>, fs: Double, durationS: Double): Triple<Int, Double?, Double>? {
        if (magnitudes.size < 10 || fs <= 0 || durationS <= 0) return null
        val filtered = bandPass(magnitudes, fs)
        val minGap = (60.0 / MAX_CADENCE_SPM * fs).roundToInt().coerceAtLeast(1)
        val win = max(5, (0.8 * fs).roundToInt())
        val peaks = mutableListOf<Int>()
        for (i in 1 until filtered.size - 1) {
            val lo = max(0, i - win)
            val hi = min(filtered.size, i + win + 1)
            val slice = filtered.subList(lo, hi)
            val mean = slice.average()
            val std = sqrt(slice.map { (it - mean) * (it - mean) }.average())
            val thr = mean + PEAK_SIGMA_K * std
            if (filtered[i] > thr && filtered[i] > filtered[i - 1] && filtered[i] >= filtered[i + 1]) {
                if (peaks.isNotEmpty() && i - peaks.last() < minGap) continue
                peaks.add(i)
            }
        }
        if (peaks.size < 2) return Triple(peaks.size, null, 0.1)
        val steps = peaks.size
        val cadence = steps / durationS * 60.0
        val conf = min(1.0, steps / 40.0) * min(1.0, fs / 8.0)
        return Triple(steps, cadence, conf)
    }

    private fun bandPass(x: List<Double>, fs: Double): List<Double> {
        if (x.size < 3) return x
        val hpAlpha = min(0.995, max(0.85, 1.0 - 2.0 * PI * 0.4 / fs))
        val hp = DoubleArray(x.size)
        var prev = x[0]
        hp[0] = 0.0
        for (i in 1 until x.size) {
            hp[i] = hpAlpha * (hp[i - 1] + x[i] - prev)
            prev = x[i]
        }
        val win = max(1, (fs / 3.5).roundToInt())
        return hp.indices.map { i ->
            var sum = 0.0
            var c = 0
            for (k in max(0, i - win)..min(hp.size - 1, i + win)) {
                sum += hp[k]; c++
            }
            sum / c
        }
    }

    fun estimateDay(
        gravity: List<GravitySample>,
        stepSamples: List<StepSample>,
        motionEstimateSteps: Int?,
        motionEstimateQuality: Double,
        ticksPerStep: Double,
    ): DayStepsResult {
        sumWrapAwareCounter(stepSamples, ticksPerStep)?.let {
            return DayStepsResult(it, "fallback_counter", 0.55, null, 0.0, "fallback_counter")
        }
        if (motionEstimateSteps != null && motionEstimateSteps > 0) {
            return DayStepsResult(
                motionEstimateSteps, "fallback_motion_estimate", motionEstimateQuality,
                null, 0.0, "fallback_motion_estimate",
            )
        }
        return DayStepsResult(null, "withheld", 0.0, null, 0.0, "withheld")
    }

    data class DayStepsResult(
        val steps: Int?,
        val stepsSource: String,
        val stepsQuality: Double,
        val cadenceSpm: Double?,
        val cadenceQuality: Double,
        val method: String,
    )
}

object ActivityComputer {
    fun compute(
        day: String,
        hr: List<HrSample>,
        gravity: List<GravitySample>,
        steps: List<StepSample>,
        profile: UserProfile,
        bodyMetricsSaved: Boolean,
        restingHR: Double,
        hrMaxOverride: Int,
        motionEstimateSteps: Int?,
        motionEstimateQuality: Double,
        paIndex: Double,
    ): ActivityDayResult? {
        if (hr.size < 60) return null
        val complete = UserProfileCompleteness.status(profile, bodyMetricsSaved)
        val stepsOut = ActivityPedometer.estimateDay(
            gravity, steps, motionEstimateSteps, motionEstimateQuality, profile.stepTicksPerStep,
        )
        val tanaka = StrainScorer.tanakaHRmax(profile.age)
        val hrMax = if (hrMaxOverride > 0) hrMaxOverride.toDouble() else tanaka
        val segments = ActivityChangePointDetector.detect(hr, gravity, steps, restingHR)
        val bouts = segments.map { seg ->
            val hrSeg = hr.filter { it.ts in seg.start..seg.end }
            val avgHR = if (hrSeg.isEmpty()) seg.meanHR else hrSeg.map { it.bpm.toDouble() }.average()
            val peak = hrSeg.maxOfOrNull { it.bpm } ?: seg.meanHR.roundToInt()
            val cls = ActivityClassifier.classify(
                ActivityClassifier.Input(seg, hrMax, restingHR, stepsOut.cadenceSpm, null, null),
            )
            val strain = StrainScorer.strain(hrSeg, hrMax, restingHR, profile.sex)
            val energy = EnergyEstimator.estimateBout(hrSeg, profile, hrMax, restingHR, cls.sport, complete, null)
            DetectedActivityBout(
                seg.start, seg.end, cls.sport, cls.confidence, avgHR, peak,
                (seg.end - seg.start).toDouble(), strain, energy.kcal, stepsOut.cadenceSpm,
                "changepoint_v${ActivityChangePointDetector.ALGO_VERSION}",
                seg.boundaryConfidence, ActivityChangePointDetector.ALGO_VERSION,
            )
        }
        val dayEnergy = EnergyEstimator.estimateDay(hr, profile, hrMax, restingHR, complete, null)
        val vo2 = Vo2maxEstimator.estimate(hrMax, restingHR, profile.age, profile.sex, paIndex, emptyList())
        val aggQ = listOf(stepsOut.stepsQuality, dayEnergy.quality, vo2.quality).average()
        return ActivityDayResult(
            day, stepsOut.steps, stepsOut.stepsSource, stepsOut.stepsQuality,
            stepsOut.cadenceSpm, stepsOut.cadenceQuality,
            dayEnergy.activeKcal, dayEnergy.bmrKcal, dayEnergy.quality, dayEnergy.method,
            vo2.vo2max, vo2.source, vo2.fitnessAge, vo2.quality,
            bouts, aggQ, ActivityEnergyAlgo.ALGO_VERSION,
        )
    }
}

data class ActivityShadowComparison(val day: String, val lines: List<String>, val result: ActivityDayResult?)

object ActivityShadow {
    fun run(input: ActivityComputerInput): ActivityShadowComparison {
        val r = ActivityComputer.compute(
            input.day, input.hr, input.gravity, input.steps, input.profile,
            input.bodyMetricsSaved, input.restingHR, input.hrMaxOverride,
            input.motionEstimateSteps, input.motionEstimateQuality, input.paIndex,
        )
        if (r == null) {
            return ActivityShadowComparison(input.day, listOf("[activity] day=${input.day} insufficient data"), null)
        }
        val lines = listOf(
            "[activity] day=${r.day} steps=${r.steps} src=${r.stepsSource} q=%.2f".format(r.stepsQuality),
            "[activity] energy method=${r.energyMethod} active=${r.activeKcalShadow?.roundToInt()} q=%.2f".format(r.energyQuality),
            "[activity] vo2=${r.vo2maxShadow?.let { "%.1f".format(it) }} src=${r.vo2maxSource} bouts=${r.workouts.size}",
        )
        return ActivityShadowComparison(input.day, lines, r)
    }
}

data class ActivityComputerInput(
    val day: String,
    val hr: List<HrSample>,
    val gravity: List<GravitySample>,
    val steps: List<StepSample>,
    val profile: UserProfile,
    val bodyMetricsSaved: Boolean,
    val restingHR: Double,
    val hrMaxOverride: Int,
    val motionEstimateSteps: Int?,
    val motionEstimateQuality: Double,
    val paIndex: Double,
)

object ActivityChangePointDetector {
    const val ALGO_VERSION = 1
    const val MIN_SEGMENT_S = 5 * 60
    const val PENALTY = 8.0

    data class ActivitySegment(
        val start: Long,
        val end: Long,
        val meanHR: Double,
        val meanMotion: Double,
        val boundaryConfidence: Double,
    )

    fun detect(hr: List<HrSample>, gravity: List<GravitySample>, steps: List<StepSample>, restingHR: Double): List<ActivitySegment> {
        if (hr.size < 60) return emptyList()
        val motion = WorkoutDetector.activitySeries(gravity)
        val mTs = motion.map { it.ts }
        val mVal = motion.map { it.intensity }
        val rows = hr.sortedBy { it.ts }.map { h ->
            val mot = WorkoutDetector.nearest(mTs, mVal, h.ts, WorkoutDetector.alignToleranceS) ?: 0.0
            Triple(h.ts, h.bpm.toDouble(), mot)
        }
        val splits = binarySegment(rows)
        val bounds = (listOf(0) + splits + listOf(rows.size)).distinct().sorted()
        val out = mutableListOf<ActivitySegment>()
        for (i in 0 until bounds.size - 1) {
            val lo = bounds[i]; val hi = bounds[i + 1]
            if (hi <= lo) continue
            val slice = rows.subList(lo, hi)
            val start = slice.first().first; val end = slice.last().first
            if (end - start < MIN_SEGMENT_S) continue
            val meanH = slice.map { it.second }.average()
            val meanM = slice.map { it.third }.average()
            if (meanH < restingHR + 15 && meanM < WorkoutDetector.MOTION_THRESHOLD * 0.5) continue
            out.add(ActivitySegment(start, end, meanH, meanM, min(1.0, (end - start) / 3600.0) * 0.85))
        }
        return out
    }

    private fun binarySegment(rows: List<Triple<Long, Double, Double>>): List<Int> {
        if (rows.size < 4) return emptyList()
        var bestSplit = -1
        var bestGain = Double.NEGATIVE_INFINITY
        val total = cost(rows)
        for (i in 2 until rows.size - 2) {
            val gain = total - cost(rows.subList(0, i)) - cost(rows.subList(i, rows.size)) - PENALTY
            if (gain > bestGain) { bestGain = gain; bestSplit = i }
        }
        if (bestSplit < 0 || bestGain <= 0) return emptyList()
        return (binarySegment(rows.subList(0, bestSplit)) +
            listOf(bestSplit) +
            binarySegment(rows.subList(bestSplit, rows.size))).sorted()
    }

    private fun cost(rows: List<Triple<Long, Double, Double>>): Double {
        if (rows.isEmpty()) return 0.0
        val mh = rows.map { it.second }.average()
        val mm = rows.map { it.third }.average()
        return rows.sumOf { (it.second - mh) * (it.second - mh) + (it.third - mm) * (it.third - mm) }
    }
}

object ActivityClassifier {
    data class Input(
        val segment: ActivityChangePointDetector.ActivitySegment,
        val hrMax: Double,
        val restingHR: Double,
        val cadenceSpm: Double?,
        val activityClassMajority: Int?,
        val gps: GpsStats?,
    )
    data class GpsStats(val medianSpeedMps: Double, val maxSpeedMps: Double)
    data class Classification(val sport: ActivitySport, val confidence: Double)

    fun classify(input: Input): Classification {
        var scores = mutableMapOf(
            ActivitySport.walk to 0.2, ActivitySport.run to 0.2,
            ActivitySport.cycle to 0.2, ActivitySport.other to 0.3,
        )
        input.cadenceSpm?.let { c ->
            if (c >= 150) scores[ActivitySport.run] = scores.getValue(ActivitySport.run) + 0.45
            else if (c >= 110) scores[ActivitySport.walk] = scores.getValue(ActivitySport.walk) + 0.4
        }
        val best = scores.maxByOrNull { it.value }!!
        val sum = scores.values.sum()
        return Classification(best.key, if (sum > 0) min(0.95, best.value / sum) else 0.3)
    }
}

object EnergyEstimator {
    data class BoutResult(val kcal: Double?, val quality: Double, val method: String)
    data class DayResult(val activeKcal: Double?, val bmrKcal: Double?, val quality: Double, val method: String)

    fun mifflinBmr(profile: UserProfile): Double {
        return if (profile.sex.lowercase() == "female") {
            10 * profile.weightKg + 6.25 * profile.heightCm - 5 * profile.age - 161
        } else {
            10 * profile.weightKg + 6.25 * profile.heightCm - 5 * profile.age + 5
        }
    }

    fun estimateBout(
        hr: List<HrSample>, profile: UserProfile, hrmax: Double, restingHR: Double,
        sport: ActivitySport, complete: Boolean, bodyFatPct: Double?,
    ): BoutResult {
        if (complete && hr.isNotEmpty()) {
            val (kcal, _) = Calories.estimateBoutCalories(hr, profile, hrmax, restingHR)
            return BoutResult(kcal, 0.75, "keytel")
        }
        if (!complete) return BoutResult(null, 0.0, "withheld")
        return BoutResult(null, 0.0, "withheld")
    }

    fun estimateDay(
        hr: List<HrSample>, profile: UserProfile, hrmax: Double, restingHR: Double,
        complete: Boolean, bodyFatPct: Double?,
    ): DayResult {
        if (!complete) return DayResult(null, null, 0.0, "withheld")
        val bmr = max(800.0, mifflinBmr(profile))
        val active = Calories.estimateDayCalories(hr, profile, hrmax, restingHR)
        return DayResult(active, bmr, if (hr.isEmpty()) 0.3 else 0.7, "keytel")
    }
}

object Vo2maxEstimator {
    const val UTH_FACTOR = 15.3
    data class Result(val vo2max: Double?, val source: String, val quality: Double, val fitnessAge: Double?)

    fun estimate(
        hrMax: Double, restingHR: Double, age: Double, sex: String, paIndex: Double,
        gpsPoints: List<Pair<Double, Double>>,
    ): Result {
        if (hrMax <= restingHR || restingHR < 35) return Result(null, "withheld", 0.0, null)
        val vo2 = UTH_FACTOR * (hrMax / restingHR)
        val fa = FitnessAgeEngine.fitnessAge(age, sex, restingHR, paIndex)
        return Result(vo2, "uth_sorensen", 0.55, fa)
    }
}
