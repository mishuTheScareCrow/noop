import Foundation
import WhoopProtocol

// Shared types for the raw signal-quality pipeline (pure, no I/O).

/// Version of the combined signal-quality algorithms; bump when detection/scoring rules change.
public enum SignalQualityAlgo {
    public static let ALGO_VERSION = 1
    /// Default epoch width for persisted windows (seconds).
    public static let defaultEpochSec = 30
    /// Default minimum quality for PPG-derived metrics when motion-gated.
    public static let defaultMinQualityForPpg: Double = 0.5
}

/// Wrist motion state for a fixed wall-clock epoch (from gravity deltas, not raw IMU).
public enum MotionState: Int, Equatable, Sendable {
    case still = 0
    case moving = 1
    case unknown = 2
}

/// Flags attached to each accepted sample after stream normalization.
public struct StreamSampleFlags: Equatable, Sendable {
    public let isDuplicate: Bool
    public let isOutOfOrder: Bool
    public let hasGapBefore: Bool

    public init(isDuplicate: Bool = false, isOutOfOrder: Bool = false, hasGapBefore: Bool = false) {
        self.isDuplicate = isDuplicate
        self.isOutOfOrder = isOutOfOrder
        self.hasGapBefore = hasGapBefore
    }

    public static let clean = StreamSampleFlags()
}

/// Lipponen & Tarvainen (2019) beat classification label for one input R-R interval.
public enum RRBeatLabel: Equatable, Sendable {
    case normal
    case ectopic
    case missed
    case extra
    case longShort
    /// Detected but not corrected (edge case / insufficient neighbors).
    case flagged
}

/// One persisted or computed quality window (wall-clock unix epoch).
public struct SignalQualityWindow: Equatable, Sendable {
    public let windowStartTs: Int
    public let epochSec: Int
    /// Combined score in [0, 1]; low values must not back solid metrics in UI.
    public let quality: Double
    public let artifactRatio: Double
    public let coverage: Double
    public let motionState: MotionState
    public let nRrInput: Int
    public let nRrArtifact: Int
    public let algoVersion: Int

    public init(windowStartTs: Int,
                epochSec: Int = SignalQualityAlgo.defaultEpochSec,
                quality: Double,
                artifactRatio: Double,
                coverage: Double,
                motionState: MotionState,
                nRrInput: Int,
                nRrArtifact: Int,
                algoVersion: Int = SignalQualityAlgo.ALGO_VERSION) {
        self.windowStartTs = windowStartTs
        self.epochSec = epochSec
        self.quality = quality
        self.artifactRatio = artifactRatio
        self.coverage = coverage
        self.motionState = motionState
        self.nRrInput = nRrInput
        self.nRrArtifact = nRrArtifact
        self.algoVersion = algoVersion
    }

    /// True when gravity indicates stillness and overall quality is high enough for optical metrics.
    public func isStillForPpgMetrics(minQuality: Double = SignalQualityAlgo.defaultMinQualityForPpg) -> Bool {
        SignalQualityWindow.isStillForPpgMetrics(motionState: motionState, quality: quality, minQuality: minQuality)
    }

    public static func isStillForPpgMetrics(motionState: MotionState,
                                            quality: Double,
                                            minQuality: Double = SignalQualityAlgo.defaultMinQualityForPpg) -> Bool {
        motionState == .still && quality >= minQuality
    }
}

/// Configuration for `SignalQualityPipeline`.
public struct SignalQualityConfig: Equatable, Sendable {
    public var epochSec: Int
    public var motionStillThresholdG: Double
    public var coverageWeight: Double
    public var artifactWeight: Double
    public var motionWeight: Double

    public init(epochSec: Int = SignalQualityAlgo.defaultEpochSec,
                motionStillThresholdG: Double = MotionGating.defaultStillThresholdG,
                coverageWeight: Double = 0.4,
                artifactWeight: Double = 0.35,
                motionWeight: Double = 0.25) {
        self.epochSec = epochSec
        self.motionStillThresholdG = motionStillThresholdG
        self.coverageWeight = coverageWeight
        self.artifactWeight = artifactWeight
        self.motionWeight = motionWeight
    }
}

/// Align a unix second to the start of a fixed-width epoch (integer math — DST-safe).
public func signalQualityWindowStart(ts: Int, epochSec: Int = SignalQualityAlgo.defaultEpochSec) -> Int {
    guard epochSec > 0 else { return ts }
    return (ts / epochSec) * epochSec
}
