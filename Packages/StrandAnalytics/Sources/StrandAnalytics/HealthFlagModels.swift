import Foundation

/// Baseline-deviation health flags — shared models. Informational only; never diagnostic.
public enum HealthFlagsAlgo {
    public static let ALGO_VERSION = 1
}

public enum HealthFlagKind: String, Equatable, Sendable, Codable, CaseIterable {
    case anomaly
    case cycleShift
    case irregularPulse
    case breathingPattern
    case daytimeStress
}

public enum HealthFlagContributor: String, Equatable, Sendable, Codable {
    case restingHR
    case hrv
    case skinTemp
    case respiration
}

public struct HealthFlagResult: Equatable, Sendable, Codable {
    public let kind: HealthFlagKind
    public let active: Bool
    /// 0…1 aggregate confidence for this flag alone.
    public let quality: Double
    public let contributors: [HealthFlagContributor]
    /// Engine method id (e.g. `anomaly_mahalanobis_cusum`).
    public let method: String
    /// Localized copy key into `HealthFlagCopy`.
    public let copyKey: String
    /// Optional structured inputs for copy templates (°C, scores, etc.).
    public let copyArgs: [String: String]

    public init(kind: HealthFlagKind, active: Bool, quality: Double,
                contributors: [HealthFlagContributor] = [],
                method: String, copyKey: String,
                copyArgs: [String: String] = [:]) {
        self.kind = kind
        self.active = active
        self.quality = quality
        self.contributors = contributors
        self.method = method
        self.copyKey = copyKey
        self.copyArgs = copyArgs
    }
}

public struct HealthDayResult: Equatable, Sendable, Codable {
    public let day: String
    public let flags: [HealthFlagResult]
    public let aggregateQuality: Double
    public let algoVersion: Int

    public init(day: String, flags: [HealthFlagResult],
                aggregateQuality: Double,
                algoVersion: Int = HealthFlagsAlgo.ALGO_VERSION) {
        self.day = day
        self.flags = flags
        self.aggregateQuality = aggregateQuality
        self.algoVersion = algoVersion
    }

    public func flag(_ kind: HealthFlagKind) -> HealthFlagResult? {
        flags.first { $0.kind == kind }
    }
}

/// Per-flag Settings toggles (all default OFF). `anomaly` mirrors legacy illness watch when migrated.
public struct HealthFlagsPrefs: Equatable, Sendable {
    public var anomaly: Bool
    public var cycle: Bool
    public var irregularPulse: Bool
    public var breathingPattern: Bool
    public var daytimeStress: Bool

    public init(anomaly: Bool = false, cycle: Bool = false,
                irregularPulse: Bool = false, breathingPattern: Bool = false,
                daytimeStress: Bool = false) {
        self.anomaly = anomaly
        self.cycle = cycle
        self.irregularPulse = irregularPulse
        self.breathingPattern = breathingPattern
        self.daytimeStress = daytimeStress
    }

    public func isEnabled(_ kind: HealthFlagKind) -> Bool {
        switch kind {
        case .anomaly: return anomaly
        case .cycleShift: return cycle
        case .irregularPulse: return irregularPulse
        case .breathingPattern: return breathingPattern
        case .daytimeStress: return daytimeStress
        }
    }
}
