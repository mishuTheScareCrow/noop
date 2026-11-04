import Foundation
import WhoopProtocol

// NightlySkinTemp.swift — in-bed wear-gated mean and deviation from personal baseline.

public enum NightlySkinTemp {

    public static let ALGO_VERSION = 1

    public struct Result: Equatable, Sendable {
        public let meanC: Double?
        public let devC: Double?
        public let suppressed: Bool
    }

    public static func compute(cleanBins: [NightlyCleanBin],
                               hr: [HRSample],
                               skinTemp: [SkinTempSample],
                               nightStart: Int,
                               nightEnd: Int,
                               baseline: BaselineState?,
                               family: DeviceFamily,
                               config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) -> Result {
        guard !cleanBins.isEmpty, !skinTemp.isEmpty else {
            return Result(meanC: nil, devC: nil, suppressed: true)
        }
        let session = SleepSession(start: nightStart, end: nightEnd, efficiency: 0,
                                   stages: [], restingHR: nil, avgHRV: nil)
        var keptTs = Set<Int>()
        for bin in cleanBins {
            for t in skinTemp where t.ts >= bin.binStartTs && t.ts < bin.binEndTs {
                keptTs.insert(t.ts)
            }
        }
        let filtered = skinTemp.filter { keptTs.contains($0.ts) }
        let funnel = AnalyticsEngine.skinTempFunnel([session], hr: hr, skinTemp: filtered, family: family)
        guard let mean = funnel.mean else {
            return Result(meanC: nil, devC: nil, suppressed: true)
        }
        let dev: Double? = baseline.flatMap { b in
            guard b.usable else { return nil }
            return Baselines.deviation(mean, state: b).delta
        }
        return Result(meanC: mean, devC: dev, suppressed: false)
    }
}
