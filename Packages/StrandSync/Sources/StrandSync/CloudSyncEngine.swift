import Foundation
import WhoopStore

/// Pull-then-push against the personal Neon replica. Phone is the BLE writer; Mac is a dashboard.
public actor CloudSyncEngine {
    private let client = CloudSyncClient()
    private var running = false

    public init() {}

    @discardableResult
    public func sync(store: WhoopStore, deviceId: String) async -> String {
        guard CloudSyncSettings.isEnabled else { return "Cloud sync is off." }
        guard CloudSyncSettings.token() != nil else { return "Sign in with Apple to sync." }
        guard CloudSyncSettings.baseURL != nil else { return "Set the sync API URL." }
        guard !running else { return "Sync already running." }
        running = true
        defer { running = false }
        do {
            let now = Int(Date().timeIntervalSince1970)
            try await store.refreshHrBuckets(deviceId: deviceId, from: now - 14 * 86_400, to: now)

            let pullSince = (try? await store.cursor(WhoopStore.cloudPullCursor)) ?? 0
            let incoming = try await client.pull(since: pullSince)
            if !incoming.isEmpty {
                try await store.applyCloudDelta(incoming)
            }

            let pushSince = (try? await store.cursor(WhoopStore.cloudPushCursor)) ?? 0
            let outgoing = try await store.fetchCloudDelta(since: pushSince, includeHrBuckets: true)
            if !outgoing.isEmpty {
                try await client.push(outgoing)
                try await store.setCursor(WhoopStore.cloudPushCursor, outgoing.until)
            }

            CloudSyncSettings.lastError = nil
            CloudSyncSettings.lastSuccessAt = Date()
            return incoming.isEmpty && outgoing.isEmpty
                ? "Up to date."
                : "Synced \(outgoing.dailyMetrics.count + incoming.dailyMetrics.count) day rows."
        } catch {
            let msg = error.localizedDescription
            CloudSyncSettings.lastError = msg
            return msg
        }
    }
}
