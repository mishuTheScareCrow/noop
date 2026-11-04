package com.noop.analytics

import com.noop.data.HrSample
import com.noop.data.RespSample
import com.noop.data.RrInterval
import com.noop.data.SkinTempSample
import com.noop.data.Spo2Sample
import com.noop.protocol.DeviceFamily

object NightlyPhysiologyAlgo {
    const val ALGO_VERSION = 1
    const val BIN_SEC = 300
    const val MIN_CLEAN_HRV_BINS = 4
    const val MIN_ROLLING_HR_BINS = 2
    const val MIN_HR_COVERAGE_FRAC = 0.5
    const val MIN_QUALITY = SignalQualityAlgo.DEFAULT_MIN_QUALITY_FOR_PPG
}

enum class RestingHrMethod(val wire: String) {
    MIN_ROLLING_5M("minRolling5m"),
    P5_FALLBACK("p5Fallback"),
}

class SuppressedMetrics private constructor(val rawValue: Int) {
    operator fun plus(other: SuppressedMetrics) = SuppressedMetrics(rawValue or other.rawValue)
    infix fun contains(flag: SuppressedMetrics) = (rawValue and flag.rawValue) != 0

    companion object {
        val NONE = SuppressedMetrics(0)
        val RESTING_HR = SuppressedMetrics(1 shl 0)
        val HRV = SuppressedMetrics(1 shl 1)
        val RESP = SuppressedMetrics(1 shl 2)
        val SKIN_TEMP = SuppressedMetrics(1 shl 3)
        val SPO2 = SuppressedMetrics(1 shl 4)
    }
}

data class NightlyPhysiologyConfig(
    val minQuality: Double = NightlyPhysiologyAlgo.MIN_QUALITY,
    val minHrCoverageFrac: Double = NightlyPhysiologyAlgo.MIN_HR_COVERAGE_FRAC,
    val minCleanHrvBins: Int = NightlyPhysiologyAlgo.MIN_CLEAN_HRV_BINS,
    val minRollingHrBins: Int = NightlyPhysiologyAlgo.MIN_ROLLING_HR_BINS,
    val spo2DesatDropFrac: Double = 0.03,
    val spo2DesatMinSec: Int = 10,
)

data class NightlyCleanBin(
    val binStartTs: Long,
    val binEndTs: Long,
    val meanQuality: Double,
)

data class NightlyPhysiologyInput(
    val day: String,
    val nightStartTs: Long,
    val nightEndTs: Long,
    val hr: List<HrSample> = emptyList(),
    val rr: List<RrInterval> = emptyList(),
    val skinTemp: List<SkinTempSample> = emptyList(),
    val spo2: List<Spo2Sample> = emptyList(),
    val resp: List<RespSample> = emptyList(),
    val qualityWindows: List<SignalQualityWindow> = emptyList(),
    val skinTempBaseline: BaselineState? = null,
    val skinTempFamily: DeviceFamily = DeviceFamily.WHOOP5,
    val config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
)

data class NightlyPhysiologyResult(
    val day: String,
    val nightStartTs: Long,
    val nightEndTs: Long,
    val restingHrBpm: Int? = null,
    val restingHrMethod: RestingHrMethod? = null,
    val lnRmssd: Double? = null,
    val sdnn: Double? = null,
    val pnn50: Double? = null,
    val sd1: Double? = null,
    val sd2: Double? = null,
    val lfPower: Double? = null,
    val hfPower: Double? = null,
    val lfHf: Double? = null,
    val respRateBpm: Double? = null,
    val respConfidence: Double? = null,
    val skinTempMeanC: Double? = null,
    val skinTempDevC: Double? = null,
    val spo2RatioMean: Double? = null,
    val spo2RatioMin: Double? = null,
    val spo2DesatEvents: Int? = null,
    val aggregateQuality: Double = 0.0,
    val nCleanBins: Int = 0,
    val suppressed: SuppressedMetrics = SuppressedMetrics.NONE,
    val algoVersion: Int = NightlyPhysiologyAlgo.ALGO_VERSION,
)

internal object NightlyPhysiologyStats {
    fun median(values: List<Double>): Double? {
        if (values.isEmpty()) return null
        val sorted = values.sorted()
        val mid = sorted.size / 2
        return if (sorted.size % 2 == 0) (sorted[mid - 1] + sorted[mid]) / 2.0 else sorted[mid]
    }
}
