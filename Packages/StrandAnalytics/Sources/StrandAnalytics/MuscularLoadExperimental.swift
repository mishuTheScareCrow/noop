import Foundation
import WhoopProtocol

/// Experimental muscular load from gravity-delta motion (not raw accelerometer).
///
/// APPROXIMATE proxy for strength / low-HR effort. Flag-gated; does not change cardio strain in v1.
public enum MuscularLoadExperimental {

    public static let ALGO_VERSION = 1

    public struct Result: Equatable, Sendable {
        public let index: Double
        public let quality: Double
    }

    /// Integrated motion above bout quiescent floor, normalized to 0–100 over ~60 min reference.
    public static func estimate(gravity: [GravitySample],
                                boutStart: Int,
                                boutEnd: Int) -> Result? {
        let grav = gravity.filter { $0.ts >= boutStart && $0.ts <= boutEnd }.sorted { $0.ts < $1.ts }
        guard grav.count >= 4 else { return nil }
        let deltas = MotionGating.gravityDeltas(grav)
        let sortedD = deltas.sorted()
        let floor = sortedD[sortedD.count / 2]
        let threshold = max(floor * 2.5, MotionGating.defaultStillThresholdG * 3)
        var motionSec = 0.0
        for i in 1..<grav.count {
            if deltas[i] > threshold {
                motionSec += Double(max(1, grav[i].ts - grav[i - 1].ts))
            }
        }
        let durationMin = max(1.0, Double(boutEnd - boutStart) / 60.0)
        let density = motionSec / (durationMin * 60.0)
        let index = min(100, (density * 120 * durationMin / 60).rounded(toPlaces: 1))
        let quality = min(1, Double(grav.count) / 120.0)
        return Result(index: index, quality: quality)
    }

    public static func dayIndex(from bouts: [Result]) -> (index: Double?, quality: Double?) {
        guard !bouts.isEmpty else { return (nil, nil) }
        let w = bouts.map(\.quality).reduce(0, +)
        guard w > 0 else { return (nil, nil) }
        let idx = bouts.reduce(0) { $0 + $1.index * $1.quality } / w
        return (idx.rounded(toPlaces: 1), min(1, w / Double(bouts.count)))
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let p = pow(10.0, Double(places))
        return (self * p).rounded() / p
    }
}
