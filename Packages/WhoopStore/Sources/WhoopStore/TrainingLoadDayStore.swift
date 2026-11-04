import Foundation
import GRDB

public struct PersistedTrainingLoadDay: Equatable, Sendable, Codable {
    public let day: String
    public let trimp: Double
    public let strain100: Double
    public let strain21: Double
    public let trimpMethod: String
    public let hrMaxUsed: Double
    public let hrMaxSource: String
    public let ctl: Double?
    public let atl: Double?
    public let tsb: Double?
    public let acwrEwma: Double?
    public let hrr1Median: Double?
    public let hrr2Median: Double?
    public let muscularLoadExperimental: Double?
    public let aggregateQuality: Double
    public let breakdownJson: String
    public let algoVersion: Int
    public let updatedAt: Int

    public init(day: String, trimp: Double, strain100: Double, strain21: Double,
                trimpMethod: String, hrMaxUsed: Double, hrMaxSource: String,
                ctl: Double?, atl: Double?, tsb: Double?, acwrEwma: Double?,
                hrr1Median: Double?, hrr2Median: Double?,
                muscularLoadExperimental: Double?, aggregateQuality: Double,
                breakdownJson: String, algoVersion: Int, updatedAt: Int) {
        self.day = day; self.trimp = trimp; self.strain100 = strain100; self.strain21 = strain21
        self.trimpMethod = trimpMethod; self.hrMaxUsed = hrMaxUsed; self.hrMaxSource = hrMaxSource
        self.ctl = ctl; self.atl = atl; self.tsb = tsb; self.acwrEwma = acwrEwma
        self.hrr1Median = hrr1Median; self.hrr2Median = hrr2Median
        self.muscularLoadExperimental = muscularLoadExperimental
        self.aggregateQuality = aggregateQuality; self.breakdownJson = breakdownJson
        self.algoVersion = algoVersion; self.updatedAt = updatedAt
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertTrainingLoadDay(_ row: PersistedTrainingLoadDay, deviceId: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO trainingLoadDay (
                    deviceId, day, trimp, strain100, strain21, trimpMethod, hrMaxUsed, hrMaxSource,
                    ctl, atl, tsb, acwrEwma, hrr1Median, hrr2Median, muscularLoadExperimental,
                    aggregateQuality, breakdownJson, algoVersion, updatedAt
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(deviceId, day) DO UPDATE SET
                    trimp = excluded.trimp, strain100 = excluded.strain100, strain21 = excluded.strain21,
                    trimpMethod = excluded.trimpMethod, hrMaxUsed = excluded.hrMaxUsed,
                    hrMaxSource = excluded.hrMaxSource, ctl = excluded.ctl, atl = excluded.atl,
                    tsb = excluded.tsb, acwrEwma = excluded.acwrEwma, hrr1Median = excluded.hrr1Median,
                    hrr2Median = excluded.hrr2Median, muscularLoadExperimental = excluded.muscularLoadExperimental,
                    aggregateQuality = excluded.aggregateQuality, breakdownJson = excluded.breakdownJson,
                    algoVersion = excluded.algoVersion, updatedAt = excluded.updatedAt
                """, arguments: [
                    deviceId, row.day, row.trimp, row.strain100, row.strain21, row.trimpMethod,
                    row.hrMaxUsed, row.hrMaxSource, row.ctl, row.atl, row.tsb, row.acwrEwma,
                    row.hrr1Median, row.hrr2Median, row.muscularLoadExperimental,
                    row.aggregateQuality, row.breakdownJson, row.algoVersion, row.updatedAt,
                ])
        }
        return 1
    }

    public func trainingLoadDay(deviceId: String, day: String) async throws -> PersistedTrainingLoadDay? {
        try syncRead { db in
            try Row.fetchOne(db, sql: """
                SELECT day, trimp, strain100, strain21, trimpMethod, hrMaxUsed, hrMaxSource,
                       ctl, atl, tsb, acwrEwma, hrr1Median, hrr2Median, muscularLoadExperimental,
                       aggregateQuality, breakdownJson, algoVersion, updatedAt
                FROM trainingLoadDay WHERE deviceId = ? AND day = ?
                """, arguments: [deviceId, day]).map { row in
                PersistedTrainingLoadDay(
                    day: row["day"], trimp: row["trimp"], strain100: row["strain100"],
                    strain21: row["strain21"], trimpMethod: row["trimpMethod"],
                    hrMaxUsed: row["hrMaxUsed"], hrMaxSource: row["hrMaxSource"],
                    ctl: row["ctl"], atl: row["atl"], tsb: row["tsb"], acwrEwma: row["acwrEwma"],
                    hrr1Median: row["hrr1Median"], hrr2Median: row["hrr2Median"],
                    muscularLoadExperimental: row["muscularLoadExperimental"],
                    aggregateQuality: row["aggregateQuality"], breakdownJson: row["breakdownJson"],
                    algoVersion: row["algoVersion"], updatedAt: row["updatedAt"])
            }
        }
    }

    public func trainingLoadDaysNeedingRecompute(deviceId: String, minVersion: Int) async throws -> [String] {
        try syncRead { db in
            try String.fetchAll(db, sql: """
                SELECT day FROM trainingLoadDay
                WHERE deviceId = ? AND algoVersion < ?
                ORDER BY day ASC
                """, arguments: [deviceId, minVersion])
        }
    }
}
