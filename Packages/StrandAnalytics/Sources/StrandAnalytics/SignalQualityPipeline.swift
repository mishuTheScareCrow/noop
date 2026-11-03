import Foundation
import WhoopProtocol

// SignalQualityPipeline.swift — orchestrates normalization, LT2019 R-R correction, motion, scoring.

public enum SignalQualityPipeline {

    public static let ALGO_VERSION = SignalQualityAlgo.ALGO_VERSION

    /// Compute per-epoch quality windows over `[rangeStart, rangeEnd)` (half-open unix seconds).
    public static func computeWindows(rr: [RRInterval],
                                      hr: [HRSample],
                                      gravity: [GravitySample],
                                      rangeStart: Int,
                                      rangeEnd: Int,
                                      config: SignalQualityConfig = SignalQualityConfig()) -> [SignalQualityWindow] {
        guard rangeEnd > rangeStart, config.epochSec > 0 else { return [] }

        let normRR = StreamIntegrity.normalizeRRIntervals(rr)
        let normHR = StreamIntegrity.normalizeHRSamples(hr)
        let normGrav = StreamIntegrity.normalizeGravitySamples(gravity)

        let rrSorted = normRR.samples
        let rrMs = rrSorted.map { Double($0.rrMs) }
        let rrTs = rrSorted.map(\.ts)
        let hrTs = normHR.samples.map(\.ts)

        let motionEpochs = MotionGating.epochMotionStates(
            gravity: normGrav.samples,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            epochSec: config.epochSec,
            stillThresholdG: config.motionStillThresholdG
        )
        let motionByStart = Dictionary(uniqueKeysWithValues: motionEpochs.map { ($0.windowStartTs, $0) })

        var windows: [SignalQualityWindow] = []
        var wStart = signalQualityWindowStart(ts: rangeStart, epochSec: config.epochSec)
        while wStart < rangeEnd {
            let wEnd = wStart + config.epochSec
            let windowRR = rrMs.enumerated().compactMap { i, v -> Double? in
                let t = rrTs[i]
                return (t >= wStart && t < wEnd) ? v : nil
            }
            let det = windowRR.count >= 3 ? RRArtifactCorrector.detect(windowRR) : RRArtifactCorrector.Detection(ectopic: [], missed: [], extra: [], longShort: [])
            let nInput = windowRR.count
            let nArtifact = det.allArtifactIndices.count
            let artifactRatio = nInput > 0 ? Double(nArtifact) / Double(nInput) : 0

            let coverage = SignalQualityScorer.combinedCoverage(
                hrTimestamps: hrTs,
                rrTimestamps: rrTs,
                windowStart: wStart,
                windowEnd: wEnd,
                epochSec: config.epochSec
            )

            let mot = motionByStart[wStart]
            let motionState = mot?.motionState ?? .unknown
            let stillFrac = mot?.stillFraction ?? 0
            let quality = SignalQualityScorer.qualityScore(
                coverage: coverage,
                artifactRatio: artifactRatio,
                motionState: motionState,
                stillFraction: stillFrac,
                config: config
            )

            windows.append(SignalQualityWindow(
                windowStartTs: wStart,
                epochSec: config.epochSec,
                quality: quality,
                artifactRatio: artifactRatio,
                coverage: coverage,
                motionState: motionState,
                nRrInput: nInput,
                nRrArtifact: nArtifact
            ))
            wStart += config.epochSec
        }
        return windows
    }
}
