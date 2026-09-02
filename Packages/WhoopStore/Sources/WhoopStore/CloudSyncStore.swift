import Foundation
import GRDB

// MARK: - Cloud sync DTOs (day-level replica; 1 Hz streams stay local)

public struct CloudTombstone: Codable, Sendable, Equatable {
    public var collection: String
    public var naturalKey: String
    public var deletedAt: Int
}

public struct CloudDailyMetric: Codable, Sendable, Equatable {
    public var deviceId: String
    public var updatedAt: Int
    public var metric: DailyMetric
}

public struct CloudSleepSession: Codable, Sendable, Equatable {
    public var deviceId: String
    public var updatedAt: Int
    public var session: CachedSleepSession
}

public struct CloudJournalEntry: Codable, Sendable, Equatable {
    public var deviceId: String
    public var updatedAt: Int
    public var entry: JournalEntry
}

public struct CloudWorkout: Codable, Sendable, Equatable {
    public var deviceId: String
    public var updatedAt: Int
    public var workout: WorkoutRow
}

public struct CloudAppleDaily: Codable, Sendable, Equatable {
    public var deviceId: String
    public var updatedAt: Int
    public var row: AppleDaily
}

public struct CloudMetricPoint: Codable, Sendable, Equatable {
    public var deviceId: String
    public var updatedAt: Int
    public var point: MetricPoint
}

public struct CloudLabMarker: Codable, Sendable, Equatable {
    public var updatedAt: Int
    public var marker: LabMarkerRow
}

public struct CloudLiveSession: Codable, Sendable, Equatable {
    public var deviceId: String
    public var updatedAt: Int
    public var session: LiveSessionRow
}

public struct CloudDayOwnership: Codable, Sendable, Equatable {
    public var day: String
    public var deviceId: String
    public var locked: Bool
    public var updatedAt: Int
}

public struct CloudHRBucket: Codable, Sendable, Equatable {
    public var deviceId: String
    public var bucketTs: Int
    public var avgBpm: Double
    public var minBpm: Double
    public var maxBpm: Double
    public var n: Int
    public var updatedAt: Int
}

public struct CloudSyncDelta: Codable, Sendable, Equatable {
    public var since: Int
    public var until: Int
    public var dailyMetrics: [CloudDailyMetric]
    public var sleepSessions: [CloudSleepSession]
    public var journal: [CloudJournalEntry]
    public var workouts: [CloudWorkout]
    public var appleDaily: [CloudAppleDaily]
    public var metricSeries: [CloudMetricPoint]
    public var labMarkers: [CloudLabMarker]
    public var liveSessions: [CloudLiveSession]
    public var dayOwnership: [CloudDayOwnership]
    public var hrBuckets: [CloudHRBucket]
    public var tombstones: [CloudTombstone]

    public init(since: Int, until: Int,
                dailyMetrics: [CloudDailyMetric] = [], sleepSessions: [CloudSleepSession] = [],
                journal: [CloudJournalEntry] = [], workouts: [CloudWorkout] = [],
                appleDaily: [CloudAppleDaily] = [], metricSeries: [CloudMetricPoint] = [],
                labMarkers: [CloudLabMarker] = [], liveSessions: [CloudLiveSession] = [],
                dayOwnership: [CloudDayOwnership] = [], hrBuckets: [CloudHRBucket] = [],
                tombstones: [CloudTombstone] = []) {
        self.since = since; self.until = until
        self.dailyMetrics = dailyMetrics; self.sleepSessions = sleepSessions
        self.journal = journal; self.workouts = workouts
        self.appleDaily = appleDaily; self.metricSeries = metricSeries
        self.labMarkers = labMarkers; self.liveSessions = liveSessions
        self.dayOwnership = dayOwnership; self.hrBuckets = hrBuckets
        self.tombstones = tombstones
    }

    public var isEmpty: Bool {
        dailyMetrics.isEmpty && sleepSessions.isEmpty && journal.isEmpty && workouts.isEmpty
            && appleDaily.isEmpty && metricSeries.isEmpty && labMarkers.isEmpty
            && liveSessions.isEmpty && dayOwnership.isEmpty && hrBuckets.isEmpty
            && tombstones.isEmpty
    }
}

extension WhoopStore {

    public static let cloudPushCursor = "cloud:pushUntil"
    public static let cloudPullCursor = "cloud:pullUntil"

    /// Incremental changeset of day-level + user-content rows (and optional HR buckets) newer than `since`.
    public func fetchCloudDelta(since: Int, includeHrBuckets: Bool = true) async throws -> CloudSyncDelta {
        let until = Int(Date().timeIntervalSince1970)
        return try syncRead { db in
            CloudSyncDelta(
                since: since,
                until: until,
                dailyMetrics: try Self.fetchDaily(db, since: since),
                sleepSessions: try Self.fetchSleep(db, since: since),
                journal: try Self.fetchJournal(db, since: since),
                workouts: try Self.fetchWorkouts(db, since: since),
                appleDaily: try Self.fetchApple(db, since: since),
                metricSeries: try Self.fetchSeries(db, since: since),
                labMarkers: try Self.fetchLabs(db, since: since),
                liveSessions: try Self.fetchLive(db, since: since),
                dayOwnership: try Self.fetchOwnership(db, since: since),
                hrBuckets: includeHrBuckets ? try Self.fetchBuckets(db, since: since) : [],
                tombstones: try Row.fetchAll(db, sql: """
                    SELECT collection, naturalKey, deletedAt FROM syncTombstone WHERE deletedAt > ?
                    """, arguments: [since]).map {
                    CloudTombstone(collection: $0["collection"], naturalKey: $0["naturalKey"],
                                   deletedAt: $0["deletedAt"])
                }
            )
        }
    }

    /// Merge a remote delta. Last-write-wins on `updatedAt`, except a local `userEdited` sleep
    /// session is never overwritten by a remote un-edited recompute.
    public func applyCloudDelta(_ delta: CloudSyncDelta) async throws {
        try syncWrite { db in
            for t in delta.tombstones {
                try Self.applyTombstone(db, t)
            }
            for r in delta.dailyMetrics { try Self.applyDaily(db, r) }
            for r in delta.sleepSessions { try Self.applySleep(db, r) }
            for r in delta.journal { try Self.applyJournal(db, r) }
            for r in delta.workouts { try Self.applyWorkout(db, r) }
            for r in delta.appleDaily { try Self.applyApple(db, r) }
            for r in delta.metricSeries { try Self.applySeries(db, r) }
            for r in delta.labMarkers { try Self.applyLab(db, r) }
            for r in delta.liveSessions { try Self.applyLive(db, r) }
            for r in delta.dayOwnership { try Self.applyOwnership(db, r) }
            for r in delta.hrBuckets { try Self.applyBucket(db, r) }
        }
        try await setCursor(Self.cloudPullCursor, delta.until)
    }

    /// Rebuild 5-minute HR buckets from `hrSample` over `[from, to]` so they can sync without 1 Hz rows.
    @discardableResult
    public func refreshHrBuckets(deviceId: String, from: Int, to: Int, bucketSeconds: Int = 300) async throws -> Int {
        try syncWrite { db in
            try db.execute(sql: """
                INSERT INTO hrBucket (deviceId, bucketTs, avgBpm, minBpm, maxBpm, n, updatedAt)
                SELECT deviceId,
                       (ts / ?) * ?,
                       AVG(bpm), MIN(bpm), MAX(bpm), COUNT(*),
                       CAST(strftime('%s','now') AS INTEGER)
                FROM hrSample
                WHERE deviceId = ? AND ts >= ? AND ts <= ?
                GROUP BY 1, 2
                ON CONFLICT(deviceId, bucketTs) DO UPDATE SET
                    avgBpm = excluded.avgBpm,
                    minBpm = excluded.minBpm,
                    maxBpm = excluded.maxBpm,
                    n = excluded.n,
                    updatedAt = excluded.updatedAt
                """, arguments: [bucketSeconds, bucketSeconds, deviceId, from, to])
            return db.changesCount
        }
    }

    public func persistedHrBuckets(deviceId: String, from: Int, to: Int) async throws -> [HRBucket] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT bucketTs, avgBpm FROM hrBucket
                WHERE deviceId = ? AND bucketTs >= ? AND bucketTs <= ?
                ORDER BY bucketTs ASC
                """, arguments: [deviceId, from, to]).map {
                HRBucket(ts: $0["bucketTs"], bpm: $0["avgBpm"])
            }
        }
    }

    // MARK: - Fetch helpers

    private static func fetchDaily(_ db: Database, since: Int) throws -> [CloudDailyMetric] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, updatedAt, day, totalSleepMin, efficiency, deepMin, remMin, lightMin,
                   disturbances, restingHr, avgHrv, recovery, strain, exerciseCount,
                   spo2Pct, skinTempDevC, respRateBpm, steps, activeKcalEst
            FROM dailyMetric WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudDailyMetric(deviceId: $0["deviceId"], updatedAt: $0["updatedAt"],
                             metric: DailyMetric(day: $0["day"], totalSleepMin: $0["totalSleepMin"],
                                                 efficiency: $0["efficiency"], deepMin: $0["deepMin"],
                                                 remMin: $0["remMin"], lightMin: $0["lightMin"],
                                                 disturbances: $0["disturbances"], restingHr: $0["restingHr"],
                                                 avgHrv: $0["avgHrv"], recovery: $0["recovery"],
                                                 strain: $0["strain"], exerciseCount: $0["exerciseCount"],
                                                 spo2Pct: $0["spo2Pct"], skinTempDevC: $0["skinTempDevC"],
                                                 respRateBpm: $0["respRateBpm"], steps: $0["steps"],
                                                 activeKcalEst: $0["activeKcalEst"]))
        }
    }

    private static func fetchSleep(_ db: Database, since: Int) throws -> [CloudSleepSession] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, updatedAt, startTs, endTs, efficiency, restingHr, avgHrv, stagesJSON,
                   userEdited, startTsAdjusted
            FROM sleepSession WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudSleepSession(deviceId: $0["deviceId"], updatedAt: $0["updatedAt"],
                              session: CachedSleepSession(startTs: $0["startTs"], endTs: $0["endTs"],
                                                          efficiency: $0["efficiency"], restingHr: $0["restingHr"],
                                                          avgHrv: $0["avgHrv"], stagesJSON: $0["stagesJSON"],
                                                          userEdited: $0["userEdited"],
                                                          startTsAdjusted: $0["startTsAdjusted"]))
        }
    }

    private static func fetchJournal(_ db: Database, since: Int) throws -> [CloudJournalEntry] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, updatedAt, day, question, answeredYes, notes, numericValue
            FROM journal WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudJournalEntry(deviceId: $0["deviceId"], updatedAt: $0["updatedAt"],
                              entry: JournalEntry(day: $0["day"], question: $0["question"],
                                                  answeredYes: ($0["answeredYes"] as Int) != 0,
                                                  notes: $0["notes"], numericValue: $0["numericValue"]))
        }
    }

    private static func fetchWorkouts(_ db: Database, since: Int) throws -> [CloudWorkout] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, updatedAt, startTs, endTs, sport, source, durationS, energyKcal,
                   avgHr, maxHr, strain, distanceM, zonesJSON, notes
            FROM workout WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudWorkout(deviceId: $0["deviceId"], updatedAt: $0["updatedAt"],
                         workout: WorkoutRow(startTs: $0["startTs"], endTs: $0["endTs"], sport: $0["sport"],
                                             source: $0["source"], durationS: $0["durationS"],
                                             energyKcal: $0["energyKcal"], avgHr: $0["avgHr"],
                                             maxHr: $0["maxHr"], strain: $0["strain"], distanceM: $0["distanceM"],
                                             zonesJSON: $0["zonesJSON"], notes: $0["notes"]))
        }
    }

    private static func fetchApple(_ db: Database, since: Int) throws -> [CloudAppleDaily] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, updatedAt, day, steps, activeKcal, basalKcal, vo2max, avgHr, maxHr,
                   walkingHr, weightKg
            FROM appleDaily WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudAppleDaily(deviceId: $0["deviceId"], updatedAt: $0["updatedAt"],
                            row: AppleDaily(day: $0["day"], steps: $0["steps"], activeKcal: $0["activeKcal"],
                                            basalKcal: $0["basalKcal"], vo2max: $0["vo2max"],
                                            avgHr: $0["avgHr"], maxHr: $0["maxHr"], walkingHr: $0["walkingHr"],
                                            weightKg: $0["weightKg"]))
        }
    }

    private static func fetchSeries(_ db: Database, since: Int) throws -> [CloudMetricPoint] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, updatedAt, day, key, value FROM metricSeries
            WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudMetricPoint(deviceId: $0["deviceId"], updatedAt: $0["updatedAt"],
                             point: MetricPoint(day: $0["day"], key: $0["key"], value: $0["value"]))
        }
    }

    private static func fetchLabs(_ db: Database, since: Int) throws -> [CloudLabMarker] {
        try Row.fetchAll(db, sql: """
            SELECT id, deviceId, markerKey, category, day, takenAt, value, valueText, unit, source,
                   note, referenceText, updatedAt
            FROM labMarker WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudLabMarker(updatedAt: $0["updatedAt"], marker: LabMarkerRow.decode($0))
        }
    }

    private static func fetchLive(_ db: Database, since: Int) throws -> [CloudLiveSession] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, updatedAt, startTs, endTs, chargeAtStart, floorBpm, ceilingBpm,
                   inBandSec, belowSec, aboveSec, pushCount, easeCount, hrSource
            FROM liveSession WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudLiveSession(deviceId: $0["deviceId"], updatedAt: $0["updatedAt"],
                             session: LiveSessionRow(startTs: $0["startTs"], endTs: $0["endTs"],
                                                     chargeAtStart: $0["chargeAtStart"],
                                                     floorBpm: $0["floorBpm"], ceilingBpm: $0["ceilingBpm"],
                                                     inBandSec: $0["inBandSec"], belowSec: $0["belowSec"],
                                                     aboveSec: $0["aboveSec"], pushCount: $0["pushCount"],
                                                     easeCount: $0["easeCount"], hrSource: $0["hrSource"]))
        }
    }

    private static func fetchOwnership(_ db: Database, since: Int) throws -> [CloudDayOwnership] {
        try Row.fetchAll(db, sql: """
            SELECT day, deviceId, locked, updatedAt FROM dayOwnership
            WHERE updatedAt > ? AND deletedAt IS NULL
            """, arguments: [since]).map {
            CloudDayOwnership(day: $0["day"], deviceId: $0["deviceId"],
                              locked: ($0["locked"] as Int) != 0, updatedAt: $0["updatedAt"])
        }
    }

    private static func fetchBuckets(_ db: Database, since: Int) throws -> [CloudHRBucket] {
        try Row.fetchAll(db, sql: """
            SELECT deviceId, bucketTs, avgBpm, minBpm, maxBpm, n, updatedAt FROM hrBucket
            WHERE updatedAt > ?
            """, arguments: [since]).map {
            CloudHRBucket(deviceId: $0["deviceId"], bucketTs: $0["bucketTs"], avgBpm: $0["avgBpm"],
                          minBpm: $0["minBpm"], maxBpm: $0["maxBpm"], n: $0["n"],
                          updatedAt: $0["updatedAt"])
        }
    }

    // MARK: - Apply helpers

    private static func localUpdatedAt(_ db: Database, sql: String, arguments: StatementArguments) throws -> Int {
        (try Int.fetchOne(db, sql: sql, arguments: arguments)) ?? 0
    }

    private static func applyDaily(_ db: Database, _ r: CloudDailyMetric) throws {
        let local = try localUpdatedAt(db, sql: "SELECT updatedAt FROM dailyMetric WHERE deviceId = ? AND day = ?",
                                       arguments: [r.deviceId, r.metric.day])
        guard r.updatedAt >= local else { return }
        let d = r.metric
        try db.execute(sql: """
            INSERT INTO dailyMetric
                (deviceId, day, totalSleepMin, efficiency, deepMin, remMin, lightMin,
                 disturbances, restingHr, avgHrv, recovery, strain, exerciseCount,
                 spo2Pct, skinTempDevC, respRateBpm, steps, activeKcalEst, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, day) DO UPDATE SET
                totalSleepMin = excluded.totalSleepMin, efficiency = excluded.efficiency,
                deepMin = excluded.deepMin, remMin = excluded.remMin, lightMin = excluded.lightMin,
                disturbances = excluded.disturbances, restingHr = excluded.restingHr,
                avgHrv = excluded.avgHrv, recovery = excluded.recovery, strain = excluded.strain,
                exerciseCount = excluded.exerciseCount, spo2Pct = excluded.spo2Pct,
                skinTempDevC = excluded.skinTempDevC, respRateBpm = excluded.respRateBpm,
                steps = excluded.steps, activeKcalEst = excluded.activeKcalEst,
                updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, d.day, d.totalSleepMin, d.efficiency, d.deepMin,
                             d.remMin, d.lightMin, d.disturbances, d.restingHr, d.avgHrv,
                             d.recovery, d.strain, d.exerciseCount, d.spo2Pct, d.skinTempDevC,
                             d.respRateBpm, d.steps, d.activeKcalEst, r.updatedAt])
    }

    private static func applySleep(_ db: Database, _ r: CloudSleepSession) throws {
        let s = r.session
        if let row = try Row.fetchOne(db, sql: """
            SELECT updatedAt, userEdited FROM sleepSession WHERE deviceId = ? AND startTs = ?
            """, arguments: [r.deviceId, s.startTs]) {
            let localEdited = (row["userEdited"] as Int) != 0
            if localEdited && !s.userEdited { return }
            if r.updatedAt < (row["updatedAt"] as Int) { return }
        }
        try db.execute(sql: """
            INSERT INTO sleepSession
                (deviceId, startTs, endTs, efficiency, restingHr, avgHrv, stagesJSON,
                 userEdited, startTsAdjusted, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, startTs) DO UPDATE SET
                endTs = excluded.endTs, efficiency = excluded.efficiency,
                restingHr = excluded.restingHr, avgHrv = excluded.avgHrv,
                stagesJSON = excluded.stagesJSON, userEdited = excluded.userEdited,
                startTsAdjusted = excluded.startTsAdjusted, updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, s.startTs, s.endTs, s.efficiency, s.restingHr, s.avgHrv,
                             s.stagesJSON, s.userEdited, s.startTsAdjusted, r.updatedAt])
    }

    private static func applyJournal(_ db: Database, _ r: CloudJournalEntry) throws {
        let e = r.entry
        let local = try localUpdatedAt(db, sql: """
            SELECT updatedAt FROM journal WHERE deviceId = ? AND day = ? AND question = ?
            """, arguments: [r.deviceId, e.day, e.question])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO journal (deviceId, day, question, answeredYes, notes, numericValue, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, day, question) DO UPDATE SET
                answeredYes = excluded.answeredYes, notes = excluded.notes,
                numericValue = excluded.numericValue, updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, e.day, e.question, e.answeredYes ? 1 : 0, e.notes,
                             e.numericValue, r.updatedAt])
    }

    private static func applyWorkout(_ db: Database, _ r: CloudWorkout) throws {
        let w = r.workout
        let local = try localUpdatedAt(db, sql: """
            SELECT updatedAt FROM workout WHERE deviceId = ? AND startTs = ? AND sport = ?
            """, arguments: [r.deviceId, w.startTs, w.sport])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO workout
                (deviceId, startTs, endTs, sport, source, durationS, energyKcal,
                 avgHr, maxHr, strain, distanceM, zonesJSON, notes, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, startTs, sport) DO UPDATE SET
                endTs = excluded.endTs, source = excluded.source, durationS = excluded.durationS,
                energyKcal = excluded.energyKcal, avgHr = excluded.avgHr, maxHr = excluded.maxHr,
                strain = excluded.strain, distanceM = excluded.distanceM, zonesJSON = excluded.zonesJSON,
                notes = excluded.notes, updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, w.startTs, w.endTs, w.sport, w.source, w.durationS,
                             w.energyKcal, w.avgHr, w.maxHr, w.strain, w.distanceM,
                             w.zonesJSON, w.notes, r.updatedAt])
    }

    private static func applyApple(_ db: Database, _ r: CloudAppleDaily) throws {
        let a = r.row
        let local = try localUpdatedAt(db, sql: "SELECT updatedAt FROM appleDaily WHERE deviceId = ? AND day = ?",
                                       arguments: [r.deviceId, a.day])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO appleDaily
                (deviceId, day, steps, activeKcal, basalKcal, vo2max, avgHr, maxHr, walkingHr, weightKg, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, day) DO UPDATE SET
                steps = excluded.steps, activeKcal = excluded.activeKcal, basalKcal = excluded.basalKcal,
                vo2max = excluded.vo2max, avgHr = excluded.avgHr, maxHr = excluded.maxHr,
                walkingHr = excluded.walkingHr, weightKg = excluded.weightKg, updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, a.day, a.steps, a.activeKcal, a.basalKcal, a.vo2max,
                             a.avgHr, a.maxHr, a.walkingHr, a.weightKg, r.updatedAt])
    }

    private static func applySeries(_ db: Database, _ r: CloudMetricPoint) throws {
        let p = r.point
        let local = try localUpdatedAt(db, sql: """
            SELECT updatedAt FROM metricSeries WHERE deviceId = ? AND day = ? AND key = ?
            """, arguments: [r.deviceId, p.day, p.key])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO metricSeries (deviceId, day, key, value, updatedAt)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, day, key) DO UPDATE SET value = excluded.value, updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, p.day, p.key, p.value, r.updatedAt])
    }

    private static func applyLab(_ db: Database, _ r: CloudLabMarker) throws {
        let m = r.marker
        let local = try localUpdatedAt(db, sql: "SELECT updatedAt FROM labMarker WHERE id = ?", arguments: [m.id])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO labMarker
                (id, deviceId, markerKey, category, day, takenAt, value, valueText, unit, source,
                 note, referenceText, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                deviceId = excluded.deviceId, markerKey = excluded.markerKey, category = excluded.category,
                day = excluded.day, takenAt = excluded.takenAt, value = excluded.value,
                valueText = excluded.valueText, unit = excluded.unit, source = excluded.source,
                note = excluded.note, referenceText = excluded.referenceText, updatedAt = excluded.updatedAt
            """, arguments: [m.id, m.deviceId, m.markerKey, m.category, m.day, m.takenAt, m.value,
                             m.valueText, m.unit, m.source, m.note, m.referenceText, r.updatedAt])
    }

    private static func applyLive(_ db: Database, _ r: CloudLiveSession) throws {
        let s = r.session
        let local = try localUpdatedAt(db, sql: """
            SELECT updatedAt FROM liveSession WHERE deviceId = ? AND startTs = ?
            """, arguments: [r.deviceId, s.startTs])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO liveSession
                (deviceId, startTs, endTs, chargeAtStart, floorBpm, ceilingBpm,
                 inBandSec, belowSec, aboveSec, pushCount, easeCount, hrSource, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, startTs) DO UPDATE SET
                endTs = excluded.endTs, chargeAtStart = excluded.chargeAtStart,
                floorBpm = excluded.floorBpm, ceilingBpm = excluded.ceilingBpm,
                inBandSec = excluded.inBandSec, belowSec = excluded.belowSec,
                aboveSec = excluded.aboveSec, pushCount = excluded.pushCount,
                easeCount = excluded.easeCount, hrSource = excluded.hrSource,
                updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, s.startTs, s.endTs, s.chargeAtStart, s.floorBpm, s.ceilingBpm,
                             s.inBandSec, s.belowSec, s.aboveSec, s.pushCount, s.easeCount,
                             s.hrSource, r.updatedAt])
    }

    private static func applyOwnership(_ db: Database, _ r: CloudDayOwnership) throws {
        let local = try localUpdatedAt(db, sql: "SELECT updatedAt FROM dayOwnership WHERE day = ?",
                                       arguments: [r.day])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO dayOwnership (day, deviceId, locked, updatedAt)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(day) DO UPDATE SET deviceId = excluded.deviceId, locked = excluded.locked,
                updatedAt = excluded.updatedAt
            """, arguments: [r.day, r.deviceId, r.locked ? 1 : 0, r.updatedAt])
    }

    private static func applyBucket(_ db: Database, _ r: CloudHRBucket) throws {
        let local = try localUpdatedAt(db, sql: """
            SELECT updatedAt FROM hrBucket WHERE deviceId = ? AND bucketTs = ?
            """, arguments: [r.deviceId, r.bucketTs])
        guard r.updatedAt >= local else { return }
        try db.execute(sql: """
            INSERT INTO hrBucket (deviceId, bucketTs, avgBpm, minBpm, maxBpm, n, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(deviceId, bucketTs) DO UPDATE SET
                avgBpm = excluded.avgBpm, minBpm = excluded.minBpm, maxBpm = excluded.maxBpm,
                n = excluded.n, updatedAt = excluded.updatedAt
            """, arguments: [r.deviceId, r.bucketTs, r.avgBpm, r.minBpm, r.maxBpm, r.n, r.updatedAt])
    }

    private static func applyTombstone(_ db: Database, _ t: CloudTombstone) throws {
        let parts = t.naturalKey.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        switch t.collection {
        case "dailyMetric" where parts.count == 2:
            try db.execute(sql: "DELETE FROM dailyMetric WHERE deviceId = ? AND day = ?",
                           arguments: [parts[0], parts[1]])
        case "sleepSession" where parts.count == 2:
            try db.execute(sql: "DELETE FROM sleepSession WHERE deviceId = ? AND startTs = ?",
                           arguments: [parts[0], Int(parts[1]) ?? 0])
        case "journal" where parts.count == 3:
            try db.execute(sql: "DELETE FROM journal WHERE deviceId = ? AND day = ? AND question = ?",
                           arguments: [parts[0], parts[1], parts[2]])
        case "workout" where parts.count == 3:
            try db.execute(sql: "DELETE FROM workout WHERE deviceId = ? AND startTs = ? AND sport = ?",
                           arguments: [parts[0], Int(parts[1]) ?? 0, parts[2]])
        case "appleDaily" where parts.count == 2:
            try db.execute(sql: "DELETE FROM appleDaily WHERE deviceId = ? AND day = ?",
                           arguments: [parts[0], parts[1]])
        case "metricSeries" where parts.count == 3:
            try db.execute(sql: "DELETE FROM metricSeries WHERE deviceId = ? AND day = ? AND key = ?",
                           arguments: [parts[0], parts[1], parts[2]])
        case "labMarker" where parts.count == 1:
            try db.execute(sql: "DELETE FROM labMarker WHERE id = ?", arguments: [parts[0]])
        case "liveSession" where parts.count == 2:
            try db.execute(sql: "DELETE FROM liveSession WHERE deviceId = ? AND startTs = ?",
                           arguments: [parts[0], Int(parts[1]) ?? 0])
        case "dayOwnership" where parts.count == 1:
            try db.execute(sql: "DELETE FROM dayOwnership WHERE day = ?", arguments: [parts[0]])
        default:
            break
        }
        try db.execute(sql: """
            INSERT INTO syncTombstone(collection, naturalKey, deletedAt)
            VALUES (?, ?, ?)
            ON CONFLICT(collection, naturalKey) DO UPDATE SET deletedAt = excluded.deletedAt
            """, arguments: [t.collection, t.naturalKey, t.deletedAt])
    }
}
