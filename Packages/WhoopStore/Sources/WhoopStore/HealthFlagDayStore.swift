import Foundation
import GRDB

public struct PersistedHealthFlagDay: Equatable, Sendable, Codable {
    public let day: String
    public let flagsJson: String
    public let aggregateQuality: Double
    public let anomalyCusum: Double
    public let algoVersion: Int
    public let updatedAt: Int

    public init(day: String, flagsJson: String, aggregateQuality: Double,
                anomalyCusum: Double, algoVersion: Int, updatedAt: Int) {
        self.day = day; self.flagsJson = flagsJson
        self.aggregateQuality = aggregateQuality
        self.anomalyCusum = anomalyCusum
        self.algoVersion = algoVersion; self.updatedAt = updatedAt
    }
}

public struct PersistedCyclePrivate: Equatable, Sendable, Codable {
    public let day: String
    public let coverlineC: Double?
    public let shiftDetected: Bool
    public let confidence: Double
    public let algoVersion: Int
    public let updatedAt: Int

    public init(day: String, coverlineC: Double?, shiftDetected: Bool,
                confidence: Double, algoVersion: Int, updatedAt: Int) {
        self.day = day; self.coverlineC = coverlineC
        self.shiftDetected = shiftDetected; self.confidence = confidence
        self.algoVersion = algoVersion; self.updatedAt = updatedAt
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertHealthFlagDay(_ row: PersistedHealthFlagDay, deviceId: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO healthFlagDay (
                    deviceId, day, flagsJson, aggregateQuality, anomalyCusum, algoVersion, updatedAt
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(deviceId, day) DO UPDATE SET
                    flagsJson = excluded.flagsJson,
                    aggregateQuality = excluded.aggregateQuality,
                    anomalyCusum = excluded.anomalyCusum,
                    algoVersion = excluded.algoVersion,
                    updatedAt = excluded.updatedAt
                """, arguments: [deviceId, row.day, row.flagsJson, row.aggregateQuality,
                                 row.anomalyCusum, row.algoVersion, row.updatedAt])
        }
        return 1
    }

    public func healthFlagDay(deviceId: String, day: String) async throws -> PersistedHealthFlagDay? {
        try syncRead { db in
            try Row.fetchOne(db, sql: """
                SELECT day, flagsJson, aggregateQuality, anomalyCusum, algoVersion, updatedAt
                FROM healthFlagDay WHERE deviceId = ? AND day = ?
                """, arguments: [deviceId, day]).map { row in
                PersistedHealthFlagDay(
                    day: row["day"],
                    flagsJson: row["flagsJson"],
                    aggregateQuality: row["aggregateQuality"],
                    anomalyCusum: row["anomalyCusum"],
                    algoVersion: row["algoVersion"],
                    updatedAt: row["updatedAt"])
            }
        }
    }

    public func priorAnomalyCusum(deviceId: String, beforeDay: String) async throws -> Double {
        try syncRead { db in
            try Double.fetchOne(db, sql: """
                SELECT anomalyCusum FROM healthFlagDay
                WHERE deviceId = ? AND day < ?
                ORDER BY day DESC LIMIT 1
                """, arguments: [deviceId, beforeDay]) ?? 0
        }
    }

    @discardableResult
    public func upsertCyclePrivate(_ row: PersistedCyclePrivate, deviceId: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO cyclePrivate (
                    deviceId, day, coverlineC, shiftDetected, confidence, algoVersion, updatedAt
                ) VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(deviceId, day) DO UPDATE SET
                    coverlineC = excluded.coverlineC,
                    shiftDetected = excluded.shiftDetected,
                    confidence = excluded.confidence,
                    algoVersion = excluded.algoVersion,
                    updatedAt = excluded.updatedAt
                """, arguments: [deviceId, row.day, row.coverlineC, row.shiftDetected ? 1 : 0,
                                 row.confidence, row.algoVersion, row.updatedAt])
        }
        return 1
    }
}
