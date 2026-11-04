import Foundation
import WhoopStore
import WhoopProtocol

public enum ActivityIndexer {

    public static let backfillPendingKey = "noopActivityEnergyBackfillPending"

    public static func persist(result: ActivityDayResult,
                               store: WhoopStore,
                               deviceId: String) async throws {
        let now = Int(Date().timeIntervalSince1970)
        let row = PersistedActivityDay(
            day: result.day,
            steps: result.steps,
            stepsSource: result.stepsSource,
            stepsQuality: result.stepsQuality,
            cadenceSpm: result.cadenceSpm,
            cadenceQuality: result.cadenceQuality,
            activeKcalShadow: result.activeKcalShadow,
            bmrKcalShadow: result.bmrKcalShadow,
            energyQuality: result.energyQuality,
            energyMethod: result.energyMethod,
            vo2maxShadow: result.vo2maxShadow,
            vo2maxSource: result.vo2maxSource,
            fitnessAgeShadow: result.fitnessAgeShadow,
            workoutsJson: ActivityShadowExporter.workoutsJSON(result.workouts),
            aggregateQuality: result.aggregateQuality,
            algoVersion: result.algoVersion,
            updatedAt: now)
        _ = try await store.upsertActivityDay(row, deviceId: deviceId)
    }

    public static func backfillIfNeeded(store: WhoopStore, deviceId: String,
                                        recompute: (String) async throws -> Void) async throws {
        let pending = UserDefaults.standard.bool(forKey: backfillPendingKey)
        let days = try await store.activityDaysNeedingRecompute(
            deviceId: deviceId, minVersion: ActivityComputer.ALGO_VERSION)
        guard pending || !days.isEmpty else { return }
        for day in days {
            try await recompute(day)
        }
        UserDefaults.standard.set(false, forKey: backfillPendingKey)
    }
}
