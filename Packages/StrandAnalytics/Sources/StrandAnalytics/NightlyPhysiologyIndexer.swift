import Foundation
import WhoopStore
import WhoopProtocol

// NightlyPhysiologyIndexer.swift — load streams + quality windows, compute, persist nightlyMetric.

public enum NightlyPhysiologyIndexer {

    /// Recompute and upsert nightly physiology for one calendar `day` over `[nightStartTs, nightEndTs)`.
    /// Caller should set the span from `SleepStageTotals.mainNightGroupIndices` (main sleep union).
    @discardableResult
    public static func refreshNightlyMetric(store: WhoopStore,
                                          deviceId: String,
                                          day: String,
                                          nightStartTs: Int,
                                          nightEndTs: Int,
                                          skinTempBaseline: BaselineState? = nil,
                                          skinTempFamily: DeviceFamily = .whoop5,
                                          config: NightlyPhysiologyConfig = NightlyPhysiologyConfig()) async throws -> NightlyPhysiologyResult {
        let limit = 500_000
        let hr = try await store.hrSamples(deviceId: deviceId, from: nightStartTs, to: nightEndTs, limit: limit)
        let rr = try await store.rrIntervals(deviceId: deviceId, from: nightStartTs, to: nightEndTs, limit: limit)
        let skin = try await store.skinTempSamples(deviceId: deviceId, from: nightStartTs, to: nightEndTs, limit: limit)
        let spo2 = try await store.spo2Samples(deviceId: deviceId, from: nightStartTs, to: nightEndTs, limit: limit)
        let resp = try await store.respSamples(deviceId: deviceId, from: nightStartTs, to: nightEndTs, limit: limit)
        let qFrom = signalQualityWindowStart(ts: nightStartTs, epochSec: SignalQualityAlgo.defaultEpochSec)
        let persistedQ = try await store.signalQualityWindows(deviceId: deviceId, from: qFrom, to: nightEndTs)
        let qualityWindows = persistedQ.map { qualityWindow(from: $0) }

        let input = NightlyPhysiologyInput(
            day: day,
            nightStartTs: nightStartTs,
            nightEndTs: nightEndTs,
            hr: hr,
            rr: rr,
            skinTemp: skin,
            spo2: spo2,
            resp: resp,
            qualityWindows: qualityWindows,
            skinTempBaseline: skinTempBaseline,
            skinTempFamily: skinTempFamily,
            config: config
        )
        let result = NightlyPhysiologyComputer.compute(input)
        let now = Int(Date().timeIntervalSince1970)
        let row = PersistedNightlyMetric(
            day: result.day,
            nightStartTs: result.nightStartTs,
            nightEndTs: result.nightEndTs,
            restingHrBpm: result.restingHrBpm,
            restingHrMethod: result.restingHrMethod?.rawValue,
            lnRmssd: result.lnRmssd,
            sdnn: result.sdnn,
            pnn50: result.pnn50,
            sd1: result.sd1,
            sd2: result.sd2,
            lfPower: result.lfPower,
            hfPower: result.hfPower,
            lfHf: result.lfHf,
            respRateBpm: result.respRateBpm,
            respConfidence: result.respConfidence,
            skinTempMeanC: result.skinTempMeanC,
            skinTempDevC: result.skinTempDevC,
            spo2RatioMean: result.spo2RatioMean,
            spo2RatioMin: result.spo2RatioMin,
            spo2DesatEvents: result.spo2DesatEvents,
            aggregateQuality: result.aggregateQuality,
            nCleanBins: result.nCleanBins,
            suppressedMetrics: result.suppressed.rawValue,
            algoVersion: result.algoVersion,
            updatedAt: now
        )
        _ = try await store.upsertNightlyMetric(row, deviceId: deviceId)
        return result
    }

    private static func qualityWindow(from row: PersistedSignalQualityWindow) -> SignalQualityWindow {
        SignalQualityWindow(
            windowStartTs: row.windowStartTs,
            epochSec: row.epochSec,
            quality: row.quality,
            artifactRatio: row.artifactRatio,
            coverage: row.coverage,
            motionState: MotionState(rawValue: row.motionState) ?? .unknown,
            nRrInput: row.nRrInput,
            nRrArtifact: row.nRrArtifact,
            algoVersion: row.algoVersion
        )
    }
}
