import Foundation
import WhoopProtocol

/// Single entry point for baseline-deviation health flags (pure, DB-free).
public enum HealthFlagsComputer {

    public struct DailyNightZ: Equatable, Sendable {
        public let day: String
        public let z: AnomalyDetectorEngine.NightZ
        public init(day: String, z: AnomalyDetectorEngine.NightZ) {
            self.day = day; self.z = z
        }
    }

    public struct DayInputs: Equatable, Sendable {
        public let day: String
        public var anomalyToday: AnomalyDetectorEngine.NightZ
        public var anomalyHistory: [AnomalyDetectorEngine.NightZ]
        public var priorAnomalyCusum: Double
        public var anomalyContext: IllnessSignalEngine.Context
        public var cycleTemps: [CycleCoverlineEngine.NightTemp]
        public var pulseToday: IrregularPulseScreening.WindowScore?
        public var pulseTrailingScores: [Double]
        public var sleepBreathing: SleepBreathingPatternFlag.NightInput?
        public var sleepBreathingBaselineCv: Double?
        public var stressToday: DaytimeStressFlag.DayScore?
        public var stressTrailingSI: [Double]
        public var anomalyDetailCopy: String?

        public init(day: String,
                    anomalyToday: AnomalyDetectorEngine.NightZ,
                    anomalyHistory: [AnomalyDetectorEngine.NightZ] = [],
                    priorAnomalyCusum: Double = 0,
                    anomalyContext: IllnessSignalEngine.Context = .init(),
                    cycleTemps: [CycleCoverlineEngine.NightTemp] = [],
                    pulseToday: IrregularPulseScreening.WindowScore? = nil,
                    pulseTrailingScores: [Double] = [],
                    sleepBreathing: SleepBreathingPatternFlag.NightInput? = nil,
                    sleepBreathingBaselineCv: Double? = nil,
                    stressToday: DaytimeStressFlag.DayScore? = nil,
                    stressTrailingSI: [Double] = [],
                    anomalyDetailCopy: String? = nil) {
            self.day = day
            self.anomalyToday = anomalyToday
            self.anomalyHistory = anomalyHistory
            self.priorAnomalyCusum = priorAnomalyCusum
            self.anomalyContext = anomalyContext
            self.cycleTemps = cycleTemps
            self.pulseToday = pulseToday
            self.pulseTrailingScores = pulseTrailingScores
            self.sleepBreathing = sleepBreathing
            self.sleepBreathingBaselineCv = sleepBreathingBaselineCv
            self.stressToday = stressToday
            self.stressTrailingSI = stressTrailingSI
            self.anomalyDetailCopy = anomalyDetailCopy
        }
    }

    public static func compute(_ input: DayInputs, prefs: HealthFlagsPrefs) -> HealthDayResult {
        var flags: [HealthFlagResult] = []

        if prefs.anomaly {
            let a = AnomalyDetectorEngine.evaluate(
                today: input.anomalyToday,
                history: input.anomalyHistory,
                priorCusum: input.priorAnomalyCusum,
                context: input.anomalyContext)
            let copyKey: HealthFlagCopy.Key = a.suppressedByConfounders ? .anomalySuppressed : .anomalyHeadsUp
            var args: [String: String] = [:]
            if let d = input.anomalyDetailCopy { args["detail"] = d }
            flags.append(HealthFlagResult(
                kind: .anomaly,
                active: a.active,
                quality: a.quality,
                contributors: a.contributors,
                method: "anomaly_mahalanobis_cusum_v\(AnomalyDetectorEngine.ALGO_VERSION)",
                copyKey: copyKey.rawValue,
                copyArgs: args))
        }

        if prefs.cycle {
            let c = CycleCoverlineEngine.evaluate(nights: input.cycleTemps)
            flags.append(HealthFlagResult(
                kind: .cycleShift,
                active: c.shiftDetected,
                quality: c.quality,
                method: "cycle_coverline_v\(CycleCoverlineEngine.ALGO_VERSION)",
                copyKey: HealthFlagCopy.Key.cycleShift.rawValue))
        }

        if prefs.irregularPulse {
            let p = IrregularPulseScreening.evaluate(today: input.pulseToday,
                                                     trailingScores: input.pulseTrailingScores)
            flags.append(HealthFlagResult(
                kind: .irregularPulse,
                active: p.active,
                quality: p.quality,
                method: "irregular_pulse_entropy_v\(IrregularPulseScreening.ALGO_VERSION)",
                copyKey: HealthFlagCopy.Key.irregularPulse.rawValue))
        }

        if prefs.breathingPattern, let sb = input.sleepBreathing {
            let b = SleepBreathingPatternFlag.evaluate(sb, baselineStableCv: input.sleepBreathingBaselineCv)
            flags.append(HealthFlagResult(
                kind: .breathingPattern,
                active: b.patternFlag,
                quality: b.quality,
                method: "sleep_breathing_pattern_v\(SleepBreathingPatternFlag.ALGO_VERSION)",
                copyKey: HealthFlagCopy.Key.breathingPattern.rawValue))
        }

        if prefs.daytimeStress {
            let s = DaytimeStressFlag.evaluate(today: input.stressToday,
                                                 trailingSI: input.stressTrailingSI)
            flags.append(HealthFlagResult(
                kind: .daytimeStress,
                active: s.active,
                quality: s.quality,
                method: "daytime_stress_baevsky_v\(DaytimeStressFlag.ALGO_VERSION)",
                copyKey: HealthFlagCopy.Key.daytimeStress.rawValue))
        }

        let agg = flags.isEmpty ? 0 : flags.map(\.quality).reduce(0, +) / Double(flags.count)
        return HealthDayResult(day: input.day, flags: flags, aggregateQuality: agg)
    }
}
