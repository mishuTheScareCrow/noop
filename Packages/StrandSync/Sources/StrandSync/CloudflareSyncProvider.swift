import Foundation
import WhoopStore

/// [SYNC-01] Default optional sync adapter targeting Cloudflare Workers + D1 for small relational
/// rows (daily summaries, journal, workouts, settings) and compressed + AES-GCM encrypted blobs for
/// cold raw telemetry. Uses cursor-based incremental push/pull (`updated_at`, `device_id`, `deleted_at`)
/// and idempotent upserts.
public actor CloudflareSyncProvider: SyncProvider {
    public nonisolated let id = "cloudflare_d1"
    public nonisolated let displayName = "Cloudflare Workers + D1"

    public init() {}

    private struct EncryptedEnvelope: Codable {
        let version: Int
        let cipher: String
        let payloadB64: String
        let cursorSince: Int?
        let updatedAt: Int
    }

    public func push(_ delta: CloudSyncDelta) async throws {
        guard let base = CloudSyncSettings.baseURL else { throw CloudSyncError.notConfigured }
        guard let token = CloudSyncSettings.token() else { throw CloudSyncError.notSignedIn }

        let plaintext = try JSONEncoder().encode(delta)
        let encrypted = try SyncCrypto.encrypt(plaintext)
        let envelope = EncryptedEnvelope(
            version: 1,
            cipher: "AES-256-GCM",
            payloadB64: encrypted.base64EncodedString(),
            cursorSince: nil,
            updatedAt: Int(Date().timeIntervalSince1970)
        )

        var req = URLRequest(url: base.appendingPathComponent("v1/d1/sync/push"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONEncoder().encode(envelope)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudSyncError.http((resp as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8))
        }
    }

    public func pull(since: Int) async throws -> CloudSyncDelta {
        guard let base = CloudSyncSettings.baseURL else { throw CloudSyncError.notConfigured }
        guard let token = CloudSyncSettings.token() else { throw CloudSyncError.notSignedIn }

        var comps = URLComponents(url: base.appendingPathComponent("v1/d1/sync/pull"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "since", value: String(since))]
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudSyncError.http((resp as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8))
        }

        // Decode encrypted envelope if returned by Worker, else fall back to direct delta.
        if let env = try? JSONDecoder().decode(EncryptedEnvelope.self, from: data),
           let cipherData = Data(base64Encoded: env.payloadB64) {
            let plaintext = try SyncCrypto.decrypt(cipherData)
            return try JSONDecoder().decode(CloudSyncDelta.self, from: plaintext)
        }
        return try JSONDecoder().decode(CloudSyncDelta.self, from: data)
    }

    public func pushColdTelemetrySnapshot(_ data: Data, deviceId: String, day: String) async throws {
        guard let base = CloudSyncSettings.baseURL else { throw CloudSyncError.notConfigured }
        guard let token = CloudSyncSettings.token() else { throw CloudSyncError.notSignedIn }

        let compressed = SyncCrypto.compress(data)
        let encrypted = try SyncCrypto.encrypt(compressed)

        var req = URLRequest(url: base.appendingPathComponent("v1/r2/telemetry/\(deviceId)/\(day).zlib.enc"))
        req.httpMethod = "PUT"
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = encrypted

        let (respData, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudSyncError.http((resp as? HTTPURLResponse)?.statusCode ?? 0, String(data: respData, encoding: .utf8))
        }
    }
}
