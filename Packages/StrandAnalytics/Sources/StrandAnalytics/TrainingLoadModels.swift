import Foundation

/// Training-load shadow pipeline version (recompute when bumped).
public enum TrainingLoadAlgo {
    public static let ALGO_VERSION = 1
}

public enum TrimpMethodPreference: String, Sendable, Codable, CaseIterable {
    case edwards
    case banister

    public var strainScorerMethod: StrainScorer.Method {
        switch self {
        case .edwards: return .edwards
        case .banister: return .banister
        }
    }
}

/// Persisted adaptive HRmax state (per device, UserDefaults / Android prefs).
public struct AdaptiveHRMaxState: Equatable, Sendable, Codable {
    public var smoothedObservedBpm: Double
    public var pendingPeakBpm: Double?
    public var pendingPeakDay: String?
    public var lastUpdatedDay: String?
    public var nUpdates: Int

    public init(smoothedObservedBpm: Double = 0,
                pendingPeakBpm: Double? = nil,
                pendingPeakDay: String? = nil,
                lastUpdatedDay: String? = nil,
                nUpdates: Int = 0) {
        self.smoothedObservedBpm = smoothedObservedBpm
        self.pendingPeakBpm = pendingPeakBpm
        self.pendingPeakDay = pendingPeakDay
        self.lastUpdatedDay = lastUpdatedDay
        self.nUpdates = nUpdates
    }
}

public struct WorkoutLoadContribution: Equatable, Sendable, Codable {
    public let start: Int
    public let end: Int
    public let trimpShare: Double
    public let strainShare: Double
    public let zoneMinutes: [Double]
    public let hrr1Bpm: Double?
    public let hrr2Bpm: Double?
    public let avgHr: Double
    public let peakHr: Int

    public init(start: Int, end: Int, trimpShare: Double, strainShare: Double,
                zoneMinutes: [Double], hrr1Bpm: Double?, hrr2Bpm: Double?,
                avgHr: Double, peakHr: Int) {
        self.start = start; self.end = end
        self.trimpShare = trimpShare; self.strainShare = strainShare
        self.zoneMinutes = zoneMinutes
        self.hrr1Bpm = hrr1Bpm; self.hrr2Bpm = hrr2Bpm
        self.avgHr = avgHr; self.peakHr = peakHr
    }
}

public struct EffortLoadBreakdown: Equatable, Sendable, Codable {
    public let hrMaxUsed: Double
    public let hrMaxSource: String
    public let trimpMethod: String
    public let trimp: Double
    public let strain100: Double
    public let strain21: Double
    public let zoneMinutes: [Double]
    public let workouts: [WorkoutLoadContribution]
    public let ctl: Double?
    public let atl: Double?
    public let tsb: Double?
    public let acwrEwma: Double?
    public let hrr1Median: Double?
    public let hrr2Median: Double?
    public let muscularLoadExperimental: Double?
    public let muscularLoadQuality: Double?
    public let liveStrain100: Double?
    public let deltaVsLive: Double?

    public init(hrMaxUsed: Double, hrMaxSource: String, trimpMethod: String,
                trimp: Double, strain100: Double, strain21: Double, zoneMinutes: [Double],
                workouts: [WorkoutLoadContribution], ctl: Double?, atl: Double?, tsb: Double?,
                acwrEwma: Double?, hrr1Median: Double?, hrr2Median: Double?,
                muscularLoadExperimental: Double?, muscularLoadQuality: Double?,
                liveStrain100: Double?, deltaVsLive: Double?) {
        self.hrMaxUsed = hrMaxUsed; self.hrMaxSource = hrMaxSource
        self.trimpMethod = trimpMethod; self.trimp = trimp
        self.strain100 = strain100; self.strain21 = strain21
        self.zoneMinutes = zoneMinutes; self.workouts = workouts
        self.ctl = ctl; self.atl = atl; self.tsb = tsb; self.acwrEwma = acwrEwma
        self.hrr1Median = hrr1Median; self.hrr2Median = hrr2Median
        self.muscularLoadExperimental = muscularLoadExperimental
        self.muscularLoadQuality = muscularLoadQuality
        self.liveStrain100 = liveStrain100; self.deltaVsLive = deltaVsLive
    }
}

public struct TrainingLoadDayResult: Equatable, Sendable {
    public let day: String
    public let trimp: Double
    public let strain100: Double
    public let strain21: Double
    public let trimpMethod: String
    public let hrMaxUsed: Double
    public let hrMaxSource: String
    public let ctl: Double?
    public let atl: Double?
    public let tsb: Double?
    public let acwrEwma: Double?
    public let hrr1Median: Double?
    public let hrr2Median: Double?
    public let muscularLoadExperimental: Double?
    public let aggregateQuality: Double
    public let breakdown: EffortLoadBreakdown
    public let algoVersion: Int
    public let hrMaxState: AdaptiveHRMaxState
    public let loadState: BanisterFitnessFatigue.LoadState

    public init(day: String, trimp: Double, strain100: Double, strain21: Double,
                trimpMethod: String, hrMaxUsed: Double, hrMaxSource: String,
                ctl: Double?, atl: Double?, tsb: Double?, acwrEwma: Double?,
                hrr1Median: Double?, hrr2Median: Double?,
                muscularLoadExperimental: Double?, aggregateQuality: Double,
                breakdown: EffortLoadBreakdown, algoVersion: Int,
                hrMaxState: AdaptiveHRMaxState, loadState: BanisterFitnessFatigue.LoadState) {
        self.day = day; self.trimp = trimp; self.strain100 = strain100; self.strain21 = strain21
        self.trimpMethod = trimpMethod; self.hrMaxUsed = hrMaxUsed; self.hrMaxSource = hrMaxSource
        self.ctl = ctl; self.atl = atl; self.tsb = tsb; self.acwrEwma = acwrEwma
        self.hrr1Median = hrr1Median; self.hrr2Median = hrr2Median
        self.muscularLoadExperimental = muscularLoadExperimental
        self.aggregateQuality = aggregateQuality; self.breakdown = breakdown
        self.algoVersion = algoVersion; self.hrMaxState = hrMaxState
        self.loadState = loadState
    }
}

public struct TrainingLoadShadowComparison: Equatable, Sendable {
    public let day: String
    public let lines: [String]
    public let result: TrainingLoadDayResult?
    public let exportJSON: String
}
