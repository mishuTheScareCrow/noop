import Foundation
import WhoopProtocol

// NightlyRestingHR.swift — lowest 5-minute mean HR during clean bins; 5th-percentile fallback.
//
// Follows NOOP sleep resting-HR policy (docs/ANALYTICS.md): minimum of non-overlapping 5-minute
// bin means rejects single-beat dips. Fallback uses 5th percentile of HR samples in clean bins when
// too few bin means exist.

public enum NightlyRestingHR {

    public static let ALGO_VERSION = 1

    public struct Result: Equatable, Sendable {
        public let bpm: Int?
        public let method: RestingHrMethod?
        public let suppressed: Bool
    }

    public static func compute(cleanBins: [NightlyCleanBin],
                               hr: [HRSample],
                               config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) -> Result {
        guard !cleanBins.isEmpty else {
            return Result(bpm: nil, method: nil, suppressed: true)
        }
        var binMeans: [Double] = []
        for bin in cleanBins {
            let seg = hr.filter { $0.ts >= bin.binStartTs && $0.ts < bin.binEndTs }
            guard !seg.isEmpty else { continue }
            let mean = Double(seg.reduce(0) { $0 + $1.bpm }) / Double(seg.count)
            binMeans.append(mean)
        }
        if binMeans.count >= config.minRollingHrBins, let m = binMeans.min() {
            return Result(bpm: Int(m.rounded()), method: .minRolling5m, suppressed: false)
        }
        var samples: [Double] = []
        for bin in cleanBins {
            for h in hr where h.ts >= bin.binStartTs && h.ts < bin.binEndTs {
                samples.append(Double(h.bpm))
            }
        }
        guard samples.count >= 5,
              let p5 = SleepStager.percentile(samples, 0.05) else {
            return Result(bpm: nil, method: nil, suppressed: true)
        }
        return Result(bpm: Int(p5.rounded()), method: .p5Fallback, suppressed: false)
    }
}
