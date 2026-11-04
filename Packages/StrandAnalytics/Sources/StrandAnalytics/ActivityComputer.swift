import Foundation
import WhoopProtocol

/// Orchestrates shadow activity detection, energy, and VO₂ for one calendar day.
public enum ActivityComputer {

    public static let ALGO_VERSION = 1

    public struct GpsWorkoutSpan: Sendable {
        public let start: Int
        public let end: Int
        public let speedHrPoints: [Vo2maxEstimator.SpeedHrPoint]
        public let gpsStats: ActivityClassifier.GpsStats?

        public init(start: Int, end: Int, speedHrPoints: [Vo2maxEstimator.SpeedHrPoint],
                    gpsStats: ActivityClassifier.GpsStats?) {
            self.start = start; self.end = end
            self.speedHrPoints = speedHrPoints; self.gpsStats = gpsStats
        }
    }

    public struct Input: Sendable {
        public let day: String
        public let hr: [HRSample]
        public let gravity: [GravitySample]
        public let steps: [StepSample]
        public let profile: UserProfile
        public let bodyMetricsSaved: Bool
        public let bodyFatPct: Double?
        public let restingHR: Double
        public let hrMaxOverride: Int
        public let motionIntensity: Double?
        public let motionEstimateSteps: Int?
        public let motionEstimateQuality: Double
        public let paIndex: Double
        public let gpsWorkouts: [GpsWorkoutSpan]

        public init(day: String, hr: [HRSample], gravity: [GravitySample], steps: [StepSample],
                    profile: UserProfile, bodyMetricsSaved: Bool, bodyFatPct: Double?,
                    restingHR: Double, hrMaxOverride: Int,
                    motionIntensity: Double?, motionEstimateSteps: Int?, motionEstimateQuality: Double,
                    paIndex: Double, gpsWorkouts: [GpsWorkoutSpan]) {
            self.day = day; self.hr = hr; self.gravity = gravity; self.steps = steps
            self.profile = profile; self.bodyMetricsSaved = bodyMetricsSaved
            self.bodyFatPct = bodyFatPct; self.restingHR = restingHR
            self.hrMaxOverride = hrMaxOverride
            self.motionIntensity = motionIntensity
            self.motionEstimateSteps = motionEstimateSteps
            self.motionEstimateQuality = motionEstimateQuality
            self.paIndex = paIndex; self.gpsWorkouts = gpsWorkouts
        }
    }

    public static func compute(_ input: Input) -> ActivityDayResult? {
        let completeness = UserProfileCompleteness.status(
            profile: input.profile, bodyMetricsSaved: input.bodyMetricsSaved)
        let stepsIn = ActivityPedometer.DayEstimateInput(
            gravity: input.gravity, stepSamples: input.steps,
            motionIntensity: input.motionIntensity,
            motionEstimateSteps: input.motionEstimateSteps,
            motionEstimateQuality: input.motionEstimateQuality,
            ticksPerStep: input.profile.stepTicksPerStep)
        let stepsOut = ActivityPedometer.estimateDay(stepsIn)

        let tanaka = StrainScorer.tanakaHRmax(age: input.profile.age)
        let hrMax = input.hrMaxOverride > 0 ? Double(input.hrMaxOverride) : tanaka

        let segments = ActivityChangePointDetector.detect(
            hr: input.hr, gravity: input.gravity, steps: input.steps,
            restingHR: input.restingHR)

        var bouts: [DetectedActivityBout] = []
        var boutWindows: [(start: Int, end: Int)] = []
        var allGpsPoints: [Vo2maxEstimator.SpeedHrPoint] = []

        for seg in segments {
            let cadence = stepsOut.cadenceSpm
            let ac = ActivityClassifier.activityClassMajority(
                steps: input.steps, start: seg.start, end: seg.end)
            let gps = input.gpsWorkouts.first { $0.start <= seg.end && $0.end >= seg.start }
            let cls = ActivityClassifier.classify(ActivityClassifier.Input(
                segment: seg, hrMax: hrMax, restingHR: input.restingHR,
                cadenceSpm: cadence, activityClassMajority: ac, gps: gps?.gpsStats))
            let hrSeg = input.hr.filter { $0.ts >= seg.start && $0.ts <= seg.end }
            let avgHR = hrSeg.isEmpty ? seg.meanHR : Double(hrSeg.map(\.bpm).reduce(0, +)) / Double(hrSeg.count)
            let peak = hrSeg.map(\.bpm).max() ?? Int(seg.meanHR.rounded())
            let strain = StrainScorer.strain(hrSeg, maxHR: hrMax, restingHR: input.restingHR, sex: input.profile.sex)
            let energy = EnergyEstimator.estimateBout(
                hr: hrSeg, profile: input.profile, hrmax: hrMax, restingHR: input.restingHR,
                sport: cls.sport, durationS: Double(seg.end - seg.start),
                completeness: completeness, bodyFatPct: input.bodyFatPct)
            boutWindows.append((seg.start, seg.end))
            bouts.append(DetectedActivityBout(
                start: seg.start, end: seg.end, sport: cls.sport, sportConfidence: cls.confidence,
                avgHR: avgHR, peakHR: peak, durationS: Double(seg.end - seg.start),
                strain: strain, caloriesKcal: energy.kcal, cadenceSpm: cadence,
                detectionMethod: "changepoint_v\(ActivityChangePointDetector.ALGO_VERSION)",
                boundaryConfidence: seg.boundaryConfidence,
                algoVersion: ActivityChangePointDetector.ALGO_VERSION))
            if let g = gps { allGpsPoints.append(contentsOf: g.speedHrPoints) }
        }

        let dayEnergy = EnergyEstimator.estimateDay(
            hr: input.hr, profile: input.profile, hrmax: hrMax,
            restingHR: input.restingHR, completeness: completeness,
            bodyFatPct: input.bodyFatPct, boutWindows: boutWindows)

        let vo2 = Vo2maxEstimator.estimate(
            hrMax: hrMax, restingHR: input.restingHR,
            age: input.profile.age, sex: input.profile.sex,
            paIndex: input.paIndex, gpsPoints: allGpsPoints)

        let qParts = [stepsOut.stepsQuality, dayEnergy.quality, vo2.quality]
        let aggQ = qParts.reduce(0, +) / Double(qParts.count)

        return ActivityDayResult(
            day: input.day,
            steps: stepsOut.steps, stepsSource: stepsOut.stepsSource, stepsQuality: stepsOut.stepsQuality,
            cadenceSpm: stepsOut.cadenceSpm, cadenceQuality: stepsOut.cadenceQuality,
            activeKcalShadow: dayEnergy.activeKcal, bmrKcalShadow: dayEnergy.bmrKcal,
            energyQuality: dayEnergy.quality, energyMethod: dayEnergy.method.rawValue,
            vo2maxShadow: vo2.vo2max, vo2maxSource: vo2.source, fitnessAgeShadow: vo2.fitnessAge,
            vo2Quality: vo2.quality,
            workouts: bouts, aggregateQuality: aggQ,
            algoVersion: ALGO_VERSION)
    }
}
