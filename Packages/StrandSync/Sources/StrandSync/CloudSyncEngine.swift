import Foundation
import WhoopStore

/// Optional cloud sync coordinator. Local SQLite (`WhoopStore`) is always the sole source of truth;
/// BLE capture and UI rendering never depend on cloud reachability.
public actor CloudSyncEngine {
    private let cloudflare = CloudflareSyncProvider()
    private let neon = CloudSyncClient()
    private var running = false

    public init() {}

    private func activeProvider() -> any SyncProvider {
        switch CloudSyncSettings.providerKind {
        case .cloudflareD1: return cloudflare
        case .neonPostgres: return neon
        }
    }

    @discardableResult
    public func sync(store: WhoopStore, deviceId: String, isBackgroundBatch: Bool = false) async -> String {
        guard CloudSyncSettings.isEnabled else { return "Cloud sync is off." }
        guard CloudSyncSettings.token() != nil else { return "Sign in with Apple to sync." }
        guard CloudSyncSettings.baseURL != nil else { return "Set the sync API URL." }
        if isBackgroundBatch {
            let allowed = await SyncBatchPolicy.shouldRunBatch(
                lastSuccessAt: CloudSyncSettings.lastSuccessAt,
                intervalMinutes: CloudSyncSettings.batchIntervalMinutes,
                wifiOnly: CloudSyncSettings.wifiOnly
            )
            guard allowed else { return "Batch deferred (Wi-Fi / interval policy)." }
        }
        guard !running else { return "Sync already running." }
        running = true
        defer { running = false }
        let provider = activeProvider()
        do {
            let now = Int(Date().timeIntervalSince1970)
            try await store.refreshHrBuckets(deviceId: deviceId, from: now - 14 * 86_400, to: now)

            let pullSince = (try? await store.cursor(WhoopStore.cloudPullCursor)) ?? 0
            let incoming = try await provider.pull(since: pullSince)
            if !incoming.isEmpty {
                try await store.applyCloudDelta(incoming)
            }

            let pushSince = (try? await store.cursor(WhoopStore.cloudPushCursor)) ?? 0
            let outgoing = try await store.fetchCloudDelta(since: pushSince, includeHrBuckets: true)
            if !outgoing.isEmpty {
                try await provider.push(outgoing)
                try await store.setCursor(WhoopStore.cloudPushCursor, outgoing.until)
            }

            CloudSyncSettings.lastError = nil
            CloudSyncSettings.lastSuccessAt = Date()
            return incoming.isEmpty && outgoing.isEmpty
                ? "Up to date (\(provider.displayName))."
                : "Synced \(outgoing.dailyMetrics.count + incoming.dailyMetrics.count) day rows via \(provider.displayName)."
        } catch {
            let msg = error.localizedDescription
            CloudSyncSettings.lastError = msg
            return msg
        }
    }
}
