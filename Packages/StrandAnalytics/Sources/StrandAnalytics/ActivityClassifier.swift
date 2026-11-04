import Foundation
import WhoopProtocol

/// Heuristic sport classifier for shadow activity segments (walk / run / cycle / other).
public enum ActivityClassifier {

    public static let ALGO_VERSION = 1
    public static let runCadenceSpm = 150.0
    public static let walkCadenceSpm = 110.0
    public static let cycleSpeedMps = 4.5
    public static let cycleMaxWristMotion = 0.12

    public struct GpsStats: Equatable, Sendable {
        public let medianSpeedMps: Double
        public let maxSpeedMps: Double
        public init(medianSpeedMps: Double, maxSpeedMps: Double) {
            self.medianSpeedMps = medianSpeedMps; self.maxSpeedMps = maxSpeedMps
        }
    }

    public struct Input: Sendable {
        public let segment: ActivityChangePointDetector.ActivitySegment
        public let hrMax: Double
        public let restingHR: Double
        public let cadenceSpm: Double?
        public let activityClassMajority: Int?
        public let gps: GpsStats?

        public init(segment: ActivityChangePointDetector.ActivitySegment,
                    hrMax: Double, restingHR: Double, cadenceSpm: Double?,
                    activityClassMajority: Int?, gps: GpsStats?) {
            self.segment = segment; self.hrMax = hrMax; self.restingHR = restingHR
            self.cadenceSpm = cadenceSpm; self.activityClassMajority = activityClassMajority
            self.gps = gps
        }
    }

    public struct Classification: Equatable, Sendable {
        public let sport: ActivitySport
        public let confidence: Double
    }

    public static func classify(_ input: Input) -> Classification {
        var scores: [ActivitySport: Double] = [.walk: 0.2, .run: 0.2, .cycle: 0.2, .other: 0.3]
        let hrr = max(0, min(1, (input.segment.meanHR - input.restingHR) / max(1, input.hrMax - input.restingHR)))

        if let gps = input.gps, gps.medianSpeedMps >= cycleSpeedMps,
           input.segment.meanMotion <= cycleMaxWristMotion, hrr >= 0.35 {
            scores[.cycle, default: 0] += 0.55
        }
        if let c = input.cadenceSpm {
            if c >= runCadenceSpm { scores[.run, default: 0] += 0.45 }
            else if c >= walkCadenceSpm { scores[.walk, default: 0] += 0.4 }
            else { scores[.walk, default: 0] += 0.15 }
        }
        if let ac = input.activityClassMajority {
            if ac == 2 { scores[.run, default: 0] += 0.5 }
            else if ac == 1 { scores[.walk, default: 0] += 0.45 }
        }
        if hrr >= 0.55 && input.segment.meanMotion >= 0.25 {
            scores[.run, default: 0] += 0.15
        } else if hrr >= 0.25 {
            scores[.walk, default: 0] += 0.1
        }
        if input.segment.meanMotion < cycleMaxWristMotion && hrr >= 0.4 && input.gps == nil {
            scores[.cycle, default: 0] += 0.05
        }
        let best = scores.max { $0.value < $1.value }!
        let sum = scores.values.reduce(0, +)
        let conf = sum > 0 ? min(0.95, best.value / sum) : 0.3
        return Classification(sport: best.key, confidence: conf)
    }

    /// Majority @63 class in [start, end] (1 walk, 2 run).
    public static func activityClassMajority(steps: [StepSample], start: Int, end: Int) -> Int? {
        var counts: [Int: Int] = [:]
        for s in steps where s.ts >= start && s.ts <= end {
            guard let c = s.activityClass, c == 1 || c == 2 else { continue }
            counts[c, default: 0] += 1
        }
        guard let top = counts.max(by: { $0.value < $1.value }) else { return nil }
        return top.key
    }
}
