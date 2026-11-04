import Foundation
import WhoopProtocol

// SleepBreathingPatternFlag — heuristic sleep breathing instability during elevated motion epochs.
//
// Compares respiratory interval variability (RRV) during motion-heavy sleep epochs vs stable nights.
// Pattern-based, not AHI or a sleep-apnea diagnosis.

public enum SleepBreathingPatternFlag {

    public static let ALGO_VERSION = 1
    public static let minRespSamples = 20
    public static let motionFractionThreshold = 0.25
    public static let rrvInstabilityThreshold = 1.8

    public struct NightInput: Equatable, Sendable {
        public let respIntervalsSec: [Double]
        /// Fraction of sleep epoch time classified as motion (0…1).
        public let motionFraction: Double
        public let quality: Double

        public init(respIntervalsSec: [Double], motionFraction: Double, quality: Double) {
            self.respIntervalsSec = respIntervalsSec
            self.motionFraction = motionFraction
            self.quality = quality
        }
    }

    public struct Result: Equatable, Sendable {
        public let patternFlag: Bool
        public let quality: Double
        public let rrvCv: Double?

        public init(patternFlag: Bool, quality: Double, rrvCv: Double?) {
            self.patternFlag = patternFlag; self.quality = quality; self.rrvCv = rrvCv
        }
    }

    public static func respIntervalCV(_ intervals: [Double]) -> Double? {
        guard intervals.count >= minRespSamples else { return nil }
        let mean = intervals.reduce(0, +) / Double(intervals.count)
        guard mean > 0 else { return nil }
        let varSum = intervals.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(intervals.count - 1)
        return sqrt(max(0, varSum)) / mean
    }

    public static func evaluate(_ night: NightInput,
                                baselineStableCv: Double? = nil) -> Result {
        guard night.quality >= 0.4 else {
            return Result(patternFlag: false, quality: night.quality, rrvCv: nil)
        }
        guard let cv = respIntervalCV(night.respIntervalsSec) else {
            return Result(patternFlag: false, quality: night.quality * 0.5, rrvCv: nil)
        }
        let ref = baselineStableCv ?? 0.15
        let motionHeavy = night.motionFraction >= motionFractionThreshold
        let unstable = cv >= ref * rrvInstabilityThreshold
        let flag = motionHeavy && unstable
        let quality = min(1, night.quality * (motionHeavy ? 1 : 0.6))
        return Result(patternFlag: flag, quality: quality, rrvCv: cv)
    }
}
