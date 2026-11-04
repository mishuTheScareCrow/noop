import Foundation
import GRDB

public struct PersistedActivityDay: Equatable, Sendable, Codable {
    public let day: String
    public let steps: Int?
    public let stepsSource: String?
    public let stepsQuality: Double
    public let cadenceSpm: Double?
    public let cadenceQuality: Double
    public let activeKcalShadow: Double?
    public let bmrKcalShadow: Double?
    public let energyQuality: Double
    public let energyMethod: String?
    public let vo2maxShadow: Double?
    public let vo2maxSource: String?
    public let fitnessAgeShadow: Double?
    public let workoutsJson: String
    public let aggregateQuality: Double
    public let algoVersion: Int
    public let updatedAt: Int

    public init(day: String, steps: Int?, stepsSource: String?, stepsQuality: Double,
                cadenceSpm: Double?, cadenceQuality: Double,
                activeKcalShadow: Double?, bmrKcalShadow: Double?,
                energyQuality: Double, energyMethod: String?,
                vo2maxShadow: Double?, vo2maxSource: String?, fitnessAgeShadow: Double?,
                workoutsJson: String, aggregateQuality: Double, algoVersion: Int, updatedAt: Int) {
        self.day = day; self.steps = steps; self.stepsSource = stepsSource
        self.stepsQuality = stepsQuality; self.cadenceSpm = cadenceSpm
        self.cadenceQuality = cadenceQuality
        self.activeKcalShadow = activeKcalShadow; self.bmrKcalShadow = bmrKcalShadow
        self.energyQuality = energyQuality; self.energyMethod = energyMethod
        self.vo2maxShadow = vo2maxShadow; self.vo2maxSource = vo2maxSource
        self.fitnessAgeShadow = fitnessAgeShadow; self.workoutsJson = workoutsJson
        self.aggregateQuality = aggregateQuality; self.algoVersion = algoVersion
        self.updatedAt = updatedAt
    }
}

extension WhoopStore {

    @discardableResult
    public func upsertActivityDay(_ row: PersistedActivityDay, deviceId: String) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO activityDay (
                    deviceId, day, steps, stepsSource, stepsQuality, cadenceSpm, cadenceQuality,
                    activeKcalShadow, bmrKcalShadow, energyQuality, energyMethod,
                    vo2maxShadow, vo2maxSource, fitnessAgeShadow, workoutsJson,
                    aggregateQuality, algoVersion, updatedAt
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(deviceId, day) DO UPDATE SET
                    steps = excluded.steps, stepsSource = excluded.stepsSource,
                    stepsQuality = excluded.stepsQuality, cadenceSpm = excluded.cadenceSpm,
                    cadenceQuality = excluded.cadenceQuality,
                    activeKcalShadow = excluded.activeKcalShadow, bmrKcalShadow = excluded.bmrKcalShadow,
                    energyQuality = excluded.energyQuality, energyMethod = excluded.energyMethod,
                    vo2maxShadow = excluded.vo2maxShadow, vo2maxSource = excluded.vo2maxSource,
                    fitnessAgeShadow = excluded.fitnessAgeShadow, workoutsJson = excluded.workoutsJson,
                    aggregateQuality = excluded.aggregateQuality, algoVersion = excluded.algoVersion,
                    updatedAt = excluded.updatedAt
                """, arguments: [
                    deviceId, row.day, row.steps, row.stepsSource, row.stepsQuality,
                    row.cadenceSpm, row.cadenceQuality, row.activeKcalShadow, row.bmrKcalShadow,
                    row.energyQuality, row.energyMethod, row.vo2maxShadow, row.vo2maxSource,
                    row.fitnessAgeShadow, row.workoutsJson, row.aggregateQuality,
                    row.algoVersion, row.updatedAt,
                ])
        }
        return 1
    }

    public func activityDay(deviceId: String, day: String) async throws -> PersistedActivityDay? {
        try syncRead { db in
            try Row.fetchOne(db, sql: """
                SELECT day, steps, stepsSource, stepsQuality, cadenceSpm, cadenceQuality,
                       activeKcalShadow, bmrKcalShadow, energyQuality, energyMethod,
                       vo2maxShadow, vo2maxSource, fitnessAgeShadow, workoutsJson,
                       aggregateQuality, algoVersion, updatedAt
                FROM activityDay WHERE deviceId = ? AND day = ?
                """, arguments: [deviceId, day]).map { row in
                PersistedActivityDay(
                    day: row["day"], steps: row["steps"], stepsSource: row["stepsSource"],
                    stepsQuality: row["stepsQuality"], cadenceSpm: row["cadenceSpm"],
                    cadenceQuality: row["cadenceQuality"],
                    activeKcalShadow: row["activeKcalShadow"], bmrKcalShadow: row["bmrKcalShadow"],
                    energyQuality: row["energyQuality"], energyMethod: row["energyMethod"],
                    vo2maxShadow: row["vo2maxShadow"], vo2maxSource: row["vo2maxSource"],
                    fitnessAgeShadow: row["fitnessAgeShadow"], workoutsJson: row["workoutsJson"],
                    aggregateQuality: row["aggregateQuality"], algoVersion: row["algoVersion"],
                    updatedAt: row["updatedAt"])
            }
        }
    }

    public func activityDaysNeedingRecompute(deviceId: String, minVersion: Int) async throws -> [String] {
        try syncRead { db in
            try String.fetchAll(db, sql: """
                SELECT day FROM activityDay
                WHERE deviceId = ? AND algoVersion < ?
                ORDER BY day ASC
                """, arguments: [deviceId, minVersion])
        }
    }
}
