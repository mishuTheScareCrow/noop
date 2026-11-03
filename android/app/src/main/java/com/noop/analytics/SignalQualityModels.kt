package com.noop.analytics

/** Version of the combined signal-quality algorithms; bump when detection/scoring rules change. */
object SignalQualityAlgo {
    const val ALGO_VERSION = 1
    const val DEFAULT_EPOCH_SEC = 30
    const val DEFAULT_MIN_QUALITY_FOR_PPG = 0.5
}

enum class MotionState(val code: Int) {
    STILL(0),
    MOVING(1),
    UNKNOWN(2),
    ;

    companion object {
        fun fromCode(code: Int): MotionState =
            entries.firstOrNull { it.code == code } ?: UNKNOWN
    }
}

data class StreamSampleFlags(
    val isDuplicate: Boolean = false,
    val isOutOfOrder: Boolean = false,
    val hasGapBefore: Boolean = false,
)

enum class RRBeatLabel {
    NORMAL, ECTOPIC, MISSED, EXTRA, LONG_SHORT, FLAGGED,
}

data class SignalQualityWindow(
    val windowStartTs: Long,
    val epochSec: Int = SignalQualityAlgo.DEFAULT_EPOCH_SEC,
    val quality: Double,
    val artifactRatio: Double,
    val coverage: Double,
    val motionState: MotionState,
    val nRrInput: Int,
    val nRrArtifact: Int,
    val algoVersion: Int = SignalQualityAlgo.ALGO_VERSION,
) {
    fun isStillForPpgMetrics(minQuality: Double = SignalQualityAlgo.DEFAULT_MIN_QUALITY_FOR_PPG): Boolean =
        isStillForPpgMetrics(motionState, quality, minQuality)

    companion object {
        fun isStillForPpgMetrics(
            motionState: MotionState,
            quality: Double,
            minQuality: Double = SignalQualityAlgo.DEFAULT_MIN_QUALITY_FOR_PPG,
        ): Boolean = motionState == MotionState.STILL && quality >= minQuality
    }
}

data class SignalQualityConfig(
    val epochSec: Int = SignalQualityAlgo.DEFAULT_EPOCH_SEC,
    val motionStillThresholdG: Double = MotionGating.DEFAULT_STILL_THRESHOLD_G,
    val coverageWeight: Double = 0.4,
    val artifactWeight: Double = 0.35,
    val motionWeight: Double = 0.25,
)

fun signalQualityWindowStart(ts: Long, epochSec: Int = SignalQualityAlgo.DEFAULT_EPOCH_SEC): Long {
    if (epochSec <= 0) return ts
    return (ts / epochSec) * epochSec
}
