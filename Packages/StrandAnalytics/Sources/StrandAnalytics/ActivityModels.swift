import Foundation
import WhoopProtocol

/// Shared types for shadow activity / energy analytics (`ALGO_VERSION` per module).
public enum ActivitySport: String, Codable, Sendable, Equatable {
    case walk, run, cycle, other
}

/// A classified activity bout from the change-point + classifier pipeline (shadow).
public struct DetectedActivityBout: Equatable, Sendable, Codable {
    public let start: Int
    public let end: Int
    public let sport: ActivitySport
    public let sportConfidence: Double
    public let avgHR: Double
    public let peakHR: Int
    public let durationS: Double
    public let strain: Double?
    public let caloriesKcal: Double?
    public let cadenceSpm: Double?
    public let detectionMethod: String
    public let boundaryConfidence: Double
    public let algoVersion: Int

    public init(start: Int, end: Int, sport: ActivitySport, sportConfidence: Double,
                avgHR: Double, peakHR: Int, durationS: Double, strain: Double?,
                caloriesKcal: Double?, cadenceSpm: Double?, detectionMethod: String,
                boundaryConfidence: Double, algoVersion: Int) {
        self.start = start; self.end = end; self.sport = sport
        self.sportConfidence = sportConfidence; self.avgHR = avgHR; self.peakHR = peakHR
        self.durationS = durationS; self.strain = strain; self.caloriesKcal = caloriesKcal
        self.cadenceSpm = cadenceSpm; self.detectionMethod = detectionMethod
        self.boundaryConfidence = boundaryConfidence; self.algoVersion = algoVersion
    }
}

/// One-day shadow bundle persisted to `activityDay`.
public struct ActivityDayResult: Equatable, Sendable {
    public let day: String
    public let steps: Int?
    public let stepsSource: String
    public let stepsQuality: Double
    public let cadenceSpm: Double?
    public let cadenceQuality: Double
    public let activeKcalShadow: Double?
    public let bmrKcalShadow: Double?
    public let energyQuality: Double
    public let energyMethod: String
    public let vo2maxShadow: Double?
    public let vo2maxSource: String
    public let fitnessAgeShadow: Double?
    public let vo2Quality: Double
    public let workouts: [DetectedActivityBout]
    public let aggregateQuality: Double
    public let algoVersion: Int

    public init(day: String, steps: Int?, stepsSource: String, stepsQuality: Double,
                cadenceSpm: Double?, cadenceQuality: Double,
                activeKcalShadow: Double?, bmrKcalShadow: Double?,
                energyQuality: Double, energyMethod: String,
                vo2maxShadow: Double?, vo2maxSource: String, fitnessAgeShadow: Double?,
                vo2Quality: Double, workouts: [DetectedActivityBout],
                aggregateQuality: Double, algoVersion: Int) {
        self.day = day; self.steps = steps; self.stepsSource = stepsSource
        self.stepsQuality = stepsQuality; self.cadenceSpm = cadenceSpm
        self.cadenceQuality = cadenceQuality
        self.activeKcalShadow = activeKcalShadow; self.bmrKcalShadow = bmrKcalShadow
        self.energyQuality = energyQuality; self.energyMethod = energyMethod
        self.vo2maxShadow = vo2maxShadow; self.vo2maxSource = vo2maxSource
        self.fitnessAgeShadow = fitnessAgeShadow; self.vo2Quality = vo2Quality
        self.workouts = workouts; self.aggregateQuality = aggregateQuality
        self.algoVersion = algoVersion
    }
}

public struct ActivityShadowComparison: Equatable, Sendable {
    public let day: String
    public let lines: [String]
    public let result: ActivityDayResult?
    public let exportJSON: String
}
