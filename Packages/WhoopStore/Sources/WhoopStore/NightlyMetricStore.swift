import Foundation
import GRDB

/// Persisted nightly physiology row (signal-quality gated).
public struct PersistedNightlyMetric: Equatable, Sendable, Codable {
    public let day: String
    public let nightStartTs: Int
    public let nightEndTs: Int
    public let restingHrBpm: Int?
    public let restingHrMethod: String?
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
    public let suppressedMetrics: Int
    public let algoVersion: Int
    public let updatedAt: Int

    public init(day: String,
                nightStartTs: Int,
                nightEndTs: Int,
                restingHrBpm: Int? = nil,
                restingHrMethod: String? = nil,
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
                aggregateQuality: Double,
                nCleanBins: Int,
                suppressedMetrics: Int,
                algoVersion: Int,
                updatedAt: Int) {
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
        self.suppressedMetrics = suppressedMetrics
        self.algoVersion = algoVersion
        self.updatedAt = updatedAt
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertNightlyMetric(_ row: PersistedNightlyMetric, deviceId: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO nightlyMetric (
                    deviceId, day, nightStartTs, nightEndTs, restingHrBpm, restingHrMethod,
                    lnRmssd, sdnn, pnn50, sd1, sd2, lfPower, hfPower, lfHf,
                    respRateBpm, respConfidence, skinTempMeanC, skinTempDevC,
                    spo2RatioMean, spo2RatioMin, spo2DesatEvents,
                    aggregateQuality, nCleanBins, suppressedMetrics, algoVersion, updatedAt
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(deviceId, day) DO UPDATE SET
                    nightStartTs = excluded.nightStartTs,
                    nightEndTs = excluded.nightEndTs,
                    restingHrBpm = excluded.restingHrBpm,
                    restingHrMethod = excluded.restingHrMethod,
                    lnRmssd = excluded.lnRmssd,
                    sdnn = excluded.sdnn,
                    pnn50 = excluded.pnn50,
                    sd1 = excluded.sd1,
                    sd2 = excluded.sd2,
                    lfPower = excluded.lfPower,
                    hfPower = excluded.hfPower,
                    lfHf = excluded.lfHf,
                    respRateBpm = excluded.respRateBpm,
                    respConfidence = excluded.respConfidence,
                    skinTempMeanC = excluded.skinTempMeanC,
                    skinTempDevC = excluded.skinTempDevC,
                    spo2RatioMean = excluded.spo2RatioMean,
                    spo2RatioMin = excluded.spo2RatioMin,
                    spo2DesatEvents = excluded.spo2DesatEvents,
                    aggregateQuality = excluded.aggregateQuality,
                    nCleanBins = excluded.nCleanBins,
                    suppressedMetrics = excluded.suppressedMetrics,
                    algoVersion = excluded.algoVersion,
                    updatedAt = excluded.updatedAt
                """, arguments: [
                    deviceId, row.day, row.nightStartTs, row.nightEndTs,
                    row.restingHrBpm, row.restingHrMethod,
                    row.lnRmssd, row.sdnn, row.pnn50, row.sd1, row.sd2,
                    row.lfPower, row.hfPower, row.lfHf,
                    row.respRateBpm, row.respConfidence,
                    row.skinTempMeanC, row.skinTempDevC,
                    row.spo2RatioMean, row.spo2RatioMin, row.spo2DesatEvents,
                    row.aggregateQuality, row.nCleanBins, row.suppressedMetrics,
                    row.algoVersion, row.updatedAt,
                ])
            return db.changesCount
        }
    }

    public func nightlyMetric(deviceId: String, day: String) async throws -> PersistedNightlyMetric? {
        try syncRead { db in
            guard let row = try Row.fetchOne(db, sql: """
                SELECT day, nightStartTs, nightEndTs, restingHrBpm, restingHrMethod,
                       lnRmssd, sdnn, pnn50, sd1, sd2, lfPower, hfPower, lfHf,
                       respRateBpm, respConfidence, skinTempMeanC, skinTempDevC,
                       spo2RatioMean, spo2RatioMin, spo2DesatEvents,
                       aggregateQuality, nCleanBins, suppressedMetrics, algoVersion, updatedAt
                FROM nightlyMetric WHERE deviceId = ? AND day = ?
                """, arguments: [deviceId, day]) else { return nil }
            return PersistedNightlyMetric(
                day: row["day"],
                nightStartTs: row["nightStartTs"],
                nightEndTs: row["nightEndTs"],
                restingHrBpm: row["restingHrBpm"],
                restingHrMethod: row["restingHrMethod"],
                lnRmssd: row["lnRmssd"],
                sdnn: row["sdnn"],
                pnn50: row["pnn50"],
                sd1: row["sd1"],
                sd2: row["sd2"],
                lfPower: row["lfPower"],
                hfPower: row["hfPower"],
                lfHf: row["lfHf"],
                respRateBpm: row["respRateBpm"],
                respConfidence: row["respConfidence"],
                skinTempMeanC: row["skinTempMeanC"],
                skinTempDevC: row["skinTempDevC"],
                spo2RatioMean: row["spo2RatioMean"],
                spo2RatioMin: row["spo2RatioMin"],
                spo2DesatEvents: row["spo2DesatEvents"],
                aggregateQuality: row["aggregateQuality"],
                nCleanBins: row["nCleanBins"],
                suppressedMetrics: row["suppressedMetrics"],
                algoVersion: row["algoVersion"],
                updatedAt: row["updatedAt"]
            )
        }
    }
}
