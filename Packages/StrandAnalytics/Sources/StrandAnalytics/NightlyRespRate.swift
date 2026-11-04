import Foundation
import WhoopProtocol

// NightlyRespRate.swift — fuse RSA (R-R) and resp ADC estimates with confidence weighting.

public enum NightlyRespRate {

    public static let ALGO_VERSION = 1

    public struct Result: Equatable, Sendable {
        public let rateBpm: Double?
        public let confidence: Double?
        public let suppressed: Bool
    }

    public static func compute(cleanBins: [NightlyCleanBin],
                               rr: [RRInterval],
                               resp: [RespSample],
                               config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) -> Result {
        guard !cleanBins.isEmpty else {
            return Result(rateBpm: nil, confidence: nil, suppressed: true)
        }
        var rsaRates: [Double] = []
        var adcRates: [Double] = []
        var weights: [Double] = []
        for bin in cleanBins {
            let rsa = SleepStager.respRateFromRR(rr, start: bin.binStartTs, end: bin.binEndTs)
            if rsa.isFinite {
                rsaRates.append(rsa)
                let nRr = rr.filter { $0.ts >= bin.binStartTs && $0.ts < bin.binEndTs }.count
                weights.append(sqrt(Double(max(nRr, 1))) * bin.meanQuality)
            }
            let raw = resp.filter { $0.ts >= bin.binStartTs && $0.ts < bin.binEndTs }
                .sorted { $0.ts < $1.ts }
                .map { Double($0.raw) }
            if raw.count >= 30 {
                let (rate, _) = SleepStager.respRateAndRRV(raw, dtS: 1.0)
                if rate.isFinite { adcRates.append(rate) }
            }
        }
        let rsaMed = NightlyPhysiologyStats.median(rsaRates)
        let adcMed = NightlyPhysiologyStats.median(adcRates)
        let wRsa = rsaMed != nil ? (weights.isEmpty ? 1.0 : weights.reduce(0, +) / Double(weights.count)) : 0
        let wAdc = adcMed != nil ? 1.0 : 0
        let wSum = wRsa + wAdc
        guard wSum > 0 else {
            return Result(rateBpm: nil, confidence: nil, suppressed: true)
        }
        var fused = 0.0
        if let r = rsaMed { fused += wRsa * r }
        if let a = adcMed { fused += wAdc * a }
        fused /= wSum
        let clamped = min(max(fused, SleepStager.respPlausibleRangeBpm.lowerBound),
                          SleepStager.respPlausibleRangeBpm.upperBound)
        let confidence = min(1, wSum / Double(max(cleanBins.count, 1)))
        return Result(rateBpm: clamped, confidence: confidence, suppressed: false)
    }
}
