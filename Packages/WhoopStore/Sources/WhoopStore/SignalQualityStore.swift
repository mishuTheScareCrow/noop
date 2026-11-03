import Foundation
import GRDB

/// Persisted 30 s (default) signal-quality epoch row.
public struct PersistedSignalQualityWindow: Equatable, Sendable {
    public let windowStartTs: Int
    public let epochSec: Int
    public let quality: Double
    public let artifactRatio: Double
    public let coverage: Double
    public let motionState: Int
    public let nRrInput: Int
    public let nRrArtifact: Int
    public let algoVersion: Int
    public let updatedAt: Int

    public init(windowStartTs: Int, epochSec: Int, quality: Double, artifactRatio: Double,
                coverage: Double, motionState: Int, nRrInput: Int, nRrArtifact: Int,
                algoVersion: Int, updatedAt: Int) {
        self.windowStartTs = windowStartTs
        self.epochSec = epochSec
        self.quality = quality
        self.artifactRatio = artifactRatio
        self.coverage = coverage
        self.motionState = motionState
        self.nRrInput = nRrInput
        self.nRrArtifact = nRrArtifact
        self.algoVersion = algoVersion
        self.updatedAt = updatedAt
    }
}

extension WhoopStore {

    /// Upsert computed quality windows (idempotent on natural key).
    @discardableResult
    public func upsertSignalQualityWindows(_ windows: [PersistedSignalQualityWindow],
                                           deviceId: String) async throws -> Int {
        guard !windows.isEmpty else { return 0 }
        let now = Int(Date().timeIntervalSince1970)
        return try syncWrite { db in
            let stmt = try db.cachedStatement(sql: """
                INSERT INTO signalQualityWindow
                (deviceId, windowStartTs, epochSec, quality, artifactRatio, coverage, motionState,
                 nRrInput, nRrArtifact, algoVersion, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(deviceId, windowStartTs) DO UPDATE SET
                    epochSec = excluded.epochSec,
                    quality = excluded.quality,
                    artifactRatio = excluded.artifactRatio,
                    coverage = excluded.coverage,
                    motionState = excluded.motionState,
                    nRrInput = excluded.nRrInput,
                    nRrArtifact = excluded.nRrArtifact,
                    algoVersion = excluded.algoVersion,
                    updatedAt = excluded.updatedAt
                """)
            var n = 0
            for w in windows {
                try stmt.execute(arguments: [
                    deviceId, w.windowStartTs, w.epochSec, w.quality, w.artifactRatio, w.coverage,
                    w.motionState, w.nRrInput, w.nRrArtifact, w.algoVersion, w.updatedAt > 0 ? w.updatedAt : now,
                ])
                n += db.changesCount
            }
            return n
        }
    }

    public func signalQualityWindows(deviceId: String, from: Int, to: Int) async throws -> [PersistedSignalQualityWindow] {
        try syncRead { db in
            try Row.fetchAll(db, sql: """
                SELECT windowStartTs, epochSec, quality, artifactRatio, coverage, motionState,
                       nRrInput, nRrArtifact, algoVersion, updatedAt
                FROM signalQualityWindow
                WHERE deviceId = ? AND windowStartTs >= ? AND windowStartTs <= ?
                ORDER BY windowStartTs ASC
                """, arguments: [deviceId, from, to]).map {
                PersistedSignalQualityWindow(
                    windowStartTs: $0["windowStartTs"],
                    epochSec: $0["epochSec"],
                    quality: $0["quality"],
                    artifactRatio: $0["artifactRatio"],
                    coverage: $0["coverage"],
                    motionState: $0["motionState"],
                    nRrInput: $0["nRrInput"],
                    nRrArtifact: $0["nRrArtifact"],
                    algoVersion: $0["algoVersion"],
                    updatedAt: $0["updatedAt"]
                )
            }
        }
    }
}
