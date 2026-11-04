import Foundation
import WhoopStore
import WhoopProtocol

/// Adaptive HRmax + training-load state keys (UserDefaults; twin on Android NoopPrefs).
public enum AdaptiveHRMaxStateStore {
    public static func key(deviceId: String) -> String { "noopAdaptiveHrMaxState.\(deviceId)" }

    public static func load(deviceId: String) -> AdaptiveHRMaxState {
        guard let data = UserDefaults.standard.data(forKey: key(deviceId: deviceId)),
              let s = try? JSONDecoder().decode(AdaptiveHRMaxState.self, from: data) else {
            return AdaptiveHRMaxState()
        }
        return s
    }

    public static func save(_ state: AdaptiveHRMaxState, deviceId: String) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        UserDefaults.standard.set(data, forKey: key(deviceId: deviceId))
    }
}

public enum TrimpMethodPrefs {
    public static let key = "noopTrimpMethod"

    public static var preference: TrimpMethodPreference {
        get {
            guard let raw = UserDefaults.standard.string(forKey: key),
                  let p = TrimpMethodPreference(rawValue: raw) else { return .edwards }
            return p
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

// TrainingLoadIndexer.swift — persist shadow training-load rows + backfill on algo version.

public enum TrainingLoadIndexer {

    public static let backfillPendingKey = "noopTrainingLoadBackfillPending"

    public static func persist(result: TrainingLoadDayResult,
                               store: WhoopStore,
                               deviceId: String,
                               hrMaxState: inout AdaptiveHRMaxState,
                               loadState: inout BanisterFitnessFatigue.LoadState) async throws {
        hrMaxState = result.hrMaxState
        loadState = result.loadState
        let now = Int(Date().timeIntervalSince1970)
        let row = PersistedTrainingLoadDay(
            day: result.day,
            trimp: result.trimp,
            strain100: result.strain100,
            strain21: result.strain21,
            trimpMethod: result.trimpMethod,
            hrMaxUsed: result.hrMaxUsed,
            hrMaxSource: result.hrMaxSource,
            ctl: result.ctl,
            atl: result.atl,
            tsb: result.tsb,
            acwrEwma: result.acwrEwma,
            hrr1Median: result.hrr1Median,
            hrr2Median: result.hrr2Median,
            muscularLoadExperimental: result.muscularLoadExperimental,
            aggregateQuality: result.aggregateQuality,
            breakdownJson: encodeBreakdown(result.breakdown),
            algoVersion: result.algoVersion,
            updatedAt: now)
        _ = try await store.upsertTrainingLoadDay(row, deviceId: deviceId)
    }

    @discardableResult
    public static func refreshDay(store: WhoopStore,
                                  deviceId: String,
                                  day: String,
                                  dayStartTs: Int,
                                  dayEndTs: Int,
                                  profile: UserProfile,
                                  restingHR: Double,
                                  hrMaxOverride: Int,
                                  trimpMethod: TrimpMethodPreference,
                                  muscularLoadEnabled: Bool,
                                  liveStrain100: Double?,
                                  hrMaxState: inout AdaptiveHRMaxState,
                                  loadState: inout BanisterFitnessFatigue.LoadState) async throws -> TrainingLoadDayResult? {
        let limit = 500_000
        let hr = try await store.hrSamples(deviceId: deviceId, from: dayStartTs, to: dayEndTs, limit: limit)
        let gravity = try await store.gravitySamples(deviceId: deviceId, from: dayStartTs, to: dayEndTs, limit: limit)
        let workouts = WorkoutDetector.detect(
            hr: hr, gravity: gravity, restingHR: restingHR,
            maxHR: hrMaxOverride > 0 ? Double(hrMaxOverride) : nil,
            age: profile.age > 0 ? profile.age : nil, profile: profile)
        let input = TrainingLoadComputer.Input(
            day: day, hr: hr, gravity: gravity, profile: profile,
            restingHR: restingHR, hrMaxOverride: hrMaxOverride,
            hrMaxState: hrMaxState, trimpMethod: trimpMethod,
            muscularLoadEnabled: muscularLoadEnabled,
            loadState: loadState, liveStrain100: liveStrain100, workouts: workouts)
        guard let result = TrainingLoadComputer.compute(input) else { return nil }
        try await persist(result: result, store: store, deviceId: deviceId,
                          hrMaxState: &hrMaxState, loadState: &loadState)
        AdaptiveHRMaxStateStore.save(hrMaxState, deviceId: deviceId)
        return result
    }

    public static func encodeBreakdown(_ b: EffortLoadBreakdown) -> String {
        guard let data = try? JSONEncoder().encode(b),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    /// Recompute stale days when algo version bumps.
    public static func backfillIfNeeded(store: WhoopStore,
                                        deviceId: String,
                                        days: [(day: String, startTs: Int, endTs: Int)],
                                        profile: UserProfile,
                                        restingHRForDay: (String) -> Double,
                                        hrMaxOverride: Int,
                                        trimpMethod: TrimpMethodPreference,
                                        muscularLoadEnabled: Bool,
                                        liveStrain: (String) -> Double?) async throws {
        let pending = UserDefaults.standard.bool(forKey: backfillPendingKey)
        let staleDays = try await store.trainingLoadDaysNeedingRecompute(deviceId: deviceId,
                                                                           minVersion: TrainingLoadAlgo.ALGO_VERSION)
        let targets: Set<String>
        if pending || !staleDays.isEmpty {
            targets = Set(staleDays + days.map(\.day))
        } else { return }

        var hrMaxState = AdaptiveHRMaxStateStore.load(deviceId: deviceId)
        var loadState = BanisterFitnessFatigue.LoadState()
        let ordered = days.sorted { $0.day < $1.day }
        for d in ordered where targets.contains(d.day) || pending {
            _ = try await refreshDay(
                store: store, deviceId: deviceId, day: d.day,
                dayStartTs: d.startTs, dayEndTs: d.endTs,
                profile: profile, restingHR: restingHRForDay(d.day),
                hrMaxOverride: hrMaxOverride, trimpMethod: trimpMethod,
                muscularLoadEnabled: muscularLoadEnabled,
                liveStrain100: liveStrain(d.day),
                hrMaxState: &hrMaxState, loadState: &loadState)
        }
        UserDefaults.standard.set(false, forKey: backfillPendingKey)
    }

    public static func markBackfillPending() {
        UserDefaults.standard.set(true, forKey: backfillPendingKey)
    }
}
