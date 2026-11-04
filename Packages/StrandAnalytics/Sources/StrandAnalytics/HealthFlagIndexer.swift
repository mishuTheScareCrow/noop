import Foundation
import WhoopStore

public enum HealthFlagIndexer {

    public static func persist(result: HealthDayResult,
                               anomalyCusum: Double,
                               cycle: CycleCoverlineEngine.Result?,
                               store: WhoopStore,
                               deviceId: String) async throws {
        let now = Int(Date().timeIntervalSince1970)
        let encoder = JSONEncoder()
        let flagsData = try encoder.encode(result.flags)
        let flagsJson = String(data: flagsData, encoding: .utf8) ?? "[]"
        let row = PersistedHealthFlagDay(
            day: result.day,
            flagsJson: flagsJson,
            aggregateQuality: result.aggregateQuality,
            anomalyCusum: anomalyCusum,
            algoVersion: result.algoVersion,
            updatedAt: now)
        _ = try await store.upsertHealthFlagDay(row, deviceId: deviceId)
        if let cycle {
            let cRow = PersistedCyclePrivate(
                day: result.day,
                coverlineC: cycle.coverlineC,
                shiftDetected: cycle.shiftDetected,
                confidence: cycle.quality,
                algoVersion: CycleCoverlineEngine.ALGO_VERSION,
                updatedAt: now)
            _ = try await store.upsertCyclePrivate(cRow, deviceId: deviceId)
        }
    }

    public static func decodeFlags(from row: PersistedHealthFlagDay) -> [HealthFlagResult] {
        guard let data = row.flagsJson.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([HealthFlagResult].self, from: data) else { return [] }
        return decoded
    }
}

/// Strips cycle-private tables and cycle-derived export rows unless explicitly allowed.
public enum ExportPrivacyFilter {
    public static let includeCycleInExportKey = "healthFlags.exportIncludeCycle"

    public static func shouldIncludeCycleData() -> Bool {
        UserDefaults.standard.bool(forKey: includeCycleInExportKey)
    }
}
