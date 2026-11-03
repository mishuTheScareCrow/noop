package com.noop.analytics

import com.noop.data.GravitySample
import com.noop.data.HrSample
import com.noop.data.RrInterval

object SignalQualityPipeline {
    const val ALGO_VERSION = SignalQualityAlgo.ALGO_VERSION

    fun computeWindows(
        rr: List<RrInterval>,
        hr: List<HrSample>,
        gravity: List<GravitySample>,
        rangeStart: Long,
        rangeEnd: Long,
        config: SignalQualityConfig = SignalQualityConfig(),
    ): List<SignalQualityWindow> {
        if (rangeEnd <= rangeStart || config.epochSec <= 0) return emptyList()
        val normRR = StreamIntegrity.normalizeRRIntervals(rr)
        val normHR = StreamIntegrity.normalizeHRSamples(hr)
        val normGrav = StreamIntegrity.normalizeGravitySamples(gravity)
        val rrSorted = normRR.samples
        val rrMs = rrSorted.map { it.rrMs.toDouble() }
        val rrTs = rrSorted.map { it.ts.toInt() }
        val hrTs = normHR.samples.map { it.ts.toInt() }
        val motionEpochs = MotionGating.epochMotionStates(
            normGrav.samples, rangeStart, rangeEnd, config.epochSec, config.motionStillThresholdG,
        )
        val motionByStart = motionEpochs.associateBy { it.windowStartTs }
        val windows = mutableListOf<SignalQualityWindow>()
        var wStart = signalQualityWindowStart(rangeStart, config.epochSec)
        while (wStart < rangeEnd) {
            val wEnd = wStart + config.epochSec
            val windowRR = rrMs.filterIndexed { i, _ -> rrTs[i] in wStart until wEnd }
            val det = if (windowRR.size >= 3) RRArtifactCorrector.detect(windowRR) else
                RRArtifactCorrector.Detection(emptyList(), emptyList(), emptyList(), emptyList())
            val nInput = windowRR.size
            val nArtifact = det.allArtifactIndices.size
            val artifactRatio = if (nInput > 0) nArtifact.toDouble() / nInput else 0.0
            val coverage = SignalQualityScorer.combinedCoverage(
                hrTs, rrTs, wStart.toInt(), wEnd.toInt(), config.epochSec,
            )
            val mot = motionByStart[wStart]
            val motionState = mot?.motionState ?: MotionState.UNKNOWN
            val stillFrac = mot?.stillFraction ?: 0.0
            val quality = SignalQualityScorer.qualityScore(
                coverage, artifactRatio, motionState, stillFrac, config,
            )
            windows.add(
                SignalQualityWindow(
                    windowStartTs = wStart,
                    epochSec = config.epochSec,
                    quality = quality,
                    artifactRatio = artifactRatio,
                    coverage = coverage,
                    motionState = motionState,
                    nRrInput = nInput,
                    nRrArtifact = nArtifact,
                ),
            )
            wStart += config.epochSec
        }
        return windows
    }
}
