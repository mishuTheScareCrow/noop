import Foundation
import WhoopProtocol

/// Stage A actigraphy algorithms version; bump when CK/Sadeh/fusion or bout rules change.
public enum SleepWakeActigraphyAlgo {
    public static let ALGO_VERSION = 1
    public static let epochSec: Double = 30
}

public enum SleepWakeFusionRule: Equatable, Sendable {
    /// Sleep epoch iff Cole–Kripke and Sadeh both classify sleep (default, conservative).
    case intersection
}

public struct SleepWakeActigraphyConfig: Equatable, Sendable {
    public var fusion: SleepWakeFusionRule
    public var minSleepMin: Int
    public var maxGapMin: Int
    public var applyHrConfirm: Bool

    public init(fusion: SleepWakeFusionRule = .intersection,
                minSleepMin: Int = SleepStager.minSleepMin,
                maxGapMin: Int = SleepStager.maxGapMin,
                applyHrConfirm: Bool = true) {
        self.fusion = fusion
        self.minSleepMin = minSleepMin
        self.maxGapMin = maxGapMin
        self.applyHrConfirm = applyHrConfirm
    }
}

/// Wake-only sleep bout from fused actigraphy (Stage A — no hypnogram staging).
public struct SleepWakeSession: Equatable, Sendable {
    public let start: Int
    public let end: Int
    public let isMain: Bool
    public let isNap: Bool
    public let metrics: SleepWakeMetrics

    public init(start: Int, end: Int, isMain: Bool, isNap: Bool, metrics: SleepWakeMetrics) {
        self.start = start
        self.end = end
        self.isMain = isMain
        self.isNap = isNap
        self.metrics = metrics
    }
}

/// AASM-style metrics from binary sleep/wake epochs within a bout (informational, not diagnostic).
public struct SleepWakeMetrics: Equatable, Sendable {
    public let tibSec: Double
    public let tstSec: Double
    public let solSec: Double
    public let wasoSec: Double
    public let efficiency: Double

    public init(tibSec: Double, tstSec: Double, solSec: Double, wasoSec: Double, efficiency: Double) {
        self.tibSec = tibSec
        self.tstSec = tstSec
        self.solSec = solSec
        self.wasoSec = wasoSec
        self.efficiency = efficiency
    }

    public var tibMin: Double { tibSec / 60 }
    public var tstMin: Double { tstSec / 60 }
    public var solMin: Double { solSec / 60 }
    public var wasoMin: Double { wasoSec / 60 }
}

public struct SleepWakeActigraphyResult: Equatable, Sendable {
    public let sessions: [SleepWakeSession]
    public let algoVersion: Int

    public init(sessions: [SleepWakeSession], algoVersion: Int = SleepWakeActigraphyAlgo.ALGO_VERSION) {
        self.sessions = sessions
        self.algoVersion = algoVersion
    }
}

public struct SleepWakeShadowComparison: Equatable, Sendable {
    public let day: String
    public let liveSessionCount: Int
    public let shadowSessionCount: Int
    public let shadowSessions: [SleepWakeSession]
    public let lines: [String]
    public let exportJSON: String

    public init(day: String, liveSessionCount: Int, shadowSessionCount: Int,
                shadowSessions: [SleepWakeSession],
                lines: [String], exportJSON: String) {
        self.day = day
        self.liveSessionCount = liveSessionCount
        self.shadowSessionCount = shadowSessionCount
        self.shadowSessions = shadowSessions
        self.lines = lines
        self.exportJSON = exportJSON
    }
}
