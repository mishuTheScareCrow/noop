import Foundation
import WhoopProtocol

/// Nightly physiology algorithms version; bump when gating or aggregation rules change.
public enum NightlyPhysiologyAlgo {
    public static let ALGO_VERSION = 1
    public static let binSec = 300
    public static let minCleanHrvBins = 4
    public static let minRollingHrBins = 2
    public static let minHrCoverageFrac = 0.5
    public static let minQuality = SignalQualityAlgo.defaultMinQualityForPpg
}

public enum RestingHrMethod: String, Equatable, Sendable, Codable {
    case minRolling5m = "minRolling5m"
    case p5Fallback = "p5Fallback"
}

/// Bit flags for metric families suppressed due to quality or insufficient data.
public struct SuppressedMetrics: OptionSet, Equatable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let restingHr = SuppressedMetrics(rawValue: 1 << 0)
    public static let hrv = SuppressedMetrics(rawValue: 1 << 1)
    public static let resp = SuppressedMetrics(rawValue: 1 << 2)
    public static let skinTemp = SuppressedMetrics(rawValue: 1 << 3)
    public static let spo2 = SuppressedMetrics(rawValue: 1 << 4)
}

public struct NightlyPhysiologyConfig: Equatable, Sendable {
    public var minQuality: Double
    public var minHrCoverageFrac: Double
    public var minCleanHrvBins: Int
    public var minRollingHrBins: Int
    public var spo2DesatDropFrac: Double
    public var spo2DesatMinSec: Int

    public init(minQuality: Double = NightlyPhysiologyAlgo.minQuality,
                minHrCoverageFrac: Double = NightlyPhysiologyAlgo.minHrCoverageFrac,
                minCleanHrvBins: Int = NightlyPhysiologyAlgo.minCleanHrvBins,
                minRollingHrBins: Int = NightlyPhysiologyAlgo.minRollingHrBins,
                spo2DesatDropFrac: Double = 0.03,
                spo2DesatMinSec: Int = 10) {
        self.minQuality = minQuality
        self.minHrCoverageFrac = minHrCoverageFrac
        self.minCleanHrvBins = minCleanHrvBins
        self.minRollingHrBins = minRollingHrBins
        self.spo2DesatDropFrac = spo2DesatDropFrac
        self.spo2DesatMinSec = spo2DesatMinSec
    }
}

public struct NightlyCleanBin: Equatable, Sendable {
    public let binStartTs: Int
    public let binEndTs: Int
    public let meanQuality: Double
}

public struct NightlyPhysiologyInput: Equatable, Sendable {
    public let day: String
    public let nightStartTs: Int
    public let nightEndTs: Int
    public let hr: [HRSample]
    public let rr: [RRInterval]
    public let skinTemp: [SkinTempSample]
    public let spo2: [SpO2Sample]
    public let resp: [RespSample]
    public let qualityWindows: [SignalQualityWindow]
    public let skinTempBaseline: BaselineState?
    public let skinTempFamily: DeviceFamily
    public let config: NightlyPhysiologyConfig

    public init(day: String,
                nightStartTs: Int,
                nightEndTs: Int,
                hr: [HRSample] = [],
                rr: [RRInterval] = [],
                skinTemp: [SkinTempSample] = [],
                spo2: [SpO2Sample] = [],
                resp: [RespSample] = [],
                qualityWindows: [SignalQualityWindow] = [],
                skinTempBaseline: BaselineState? = nil,
                skinTempFamily: DeviceFamily = .whoop5,
                config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) {
        self.day = day
        self.nightStartTs = nightStartTs
        self.nightEndTs = nightEndTs
        self.hr = hr
        self.rr = rr
        self.skinTemp = skinTemp
        self.spo2 = spo2
        self.resp = resp
        self.qualityWindows = qualityWindows
        self.skinTempBaseline = skinTempBaseline
        self.skinTempFamily = skinTempFamily
        self.config = config
    }
}

public struct NightlyPhysiologyResult: Equatable, Sendable {
    public let day: String
    public let nightStartTs: Int
    public let nightEndTs: Int
    public let restingHrBpm: Int?
    public let restingHrMethod: RestingHrMethod?
    public let lnRmssd: Double?
    public let sdnn: Double?
    public let pnn50: Double?
    public let sd1: Double?
    public let sd2: Double?
    public let lfPower: Double?
    public let hfPower: Double?
    public let lfHf: Double?
    public let respRateBpm: Double?
    public let respConfidence: Double?
    public let skinTempMeanC: Double?
    public let skinTempDevC: Double?
    public let spo2RatioMean: Double?
    public let spo2RatioMin: Double?
    public let spo2DesatEvents: Int?
    public let aggregateQuality: Double
    public let nCleanBins: Int
    public let suppressed: SuppressedMetrics
    public let algoVersion: Int

    public init(day: String,
                nightStartTs: Int,
                nightEndTs: Int,
                restingHrBpm: Int? = nil,
                restingHrMethod: RestingHrMethod? = nil,
                lnRmssd: Double? = nil,
                sdnn: Double? = nil,
                pnn50: Double? = nil,
                sd1: Double? = nil,
                sd2: Double? = nil,
                lfPower: Double? = nil,
                hfPower: Double? = nil,
                lfHf: Double? = nil,
                respRateBpm: Double? = nil,
                respConfidence: Double? = nil,
                skinTempMeanC: Double? = nil,
                skinTempDevC: Double? = nil,
                spo2RatioMean: Double? = nil,
                spo2RatioMin: Double? = nil,
                spo2DesatEvents: Int? = nil,
                aggregateQuality: Double = 0,
                nCleanBins: Int = 0,
                suppressed: SuppressedMetrics = [],
                algoVersion: Int = NightlyPhysiologyAlgo.ALGO_VERSION) {
        self.day = day
        self.nightStartTs = nightStartTs
        self.nightEndTs = nightEndTs
        self.restingHrBpm = restingHrBpm
        self.restingHrMethod = restingHrMethod
        self.lnRmssd = lnRmssd
        self.sdnn = sdnn
        self.pnn50 = pnn50
        self.sd1 = sd1
        self.sd2 = sd2
        self.lfPower = lfPower
        self.hfPower = hfPower
        self.lfHf = lfHf
        self.respRateBpm = respRateBpm
        self.respConfidence = respConfidence
        self.skinTempMeanC = skinTempMeanC
        self.skinTempDevC = skinTempDevC
        self.spo2RatioMean = spo2RatioMean
        self.spo2RatioMin = spo2RatioMin
        self.spo2DesatEvents = spo2DesatEvents
        self.aggregateQuality = aggregateQuality
        self.nCleanBins = nCleanBins
        self.suppressed = suppressed
        self.algoVersion = algoVersion
    }
}

enum NightlyPhysiologyStats {
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return HRVAnalyzer.median(values)
    }

    static func medianInt(_ values: [Int]) -> Double? {
        median(values.map(Double.init))
    }
}
