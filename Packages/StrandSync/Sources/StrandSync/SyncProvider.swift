import Foundation
import CryptoKit
import Compression
import Network
import Security
import WhoopStore

// MARK: - [SYNC-01] SyncProvider Interface

/// Pluggable optional cloud sync backend. Local SQLite (`WhoopStore`) always remains the source of
/// truth; BLE capture, migrations, and UI rendering never depend on network reachability or auth.
public protocol SyncProvider: Sendable {
    var id: String { get }
    var displayName: String { get }
    func push(_ delta: CloudSyncDelta) async throws
    func pull(since: Int) async throws -> CloudSyncDelta
    func pushColdTelemetrySnapshot(_ data: Data, deviceId: String, day: String) async throws
}

public extension SyncProvider {
    func pushColdTelemetrySnapshot(_ data: Data, deviceId: String, day: String) async throws {}
}

public enum SyncTargetKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case cloudflareD1 = "cloudflare_d1"
    case neonPostgres = "neon_postgres"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cloudflareD1: return "Cloudflare Workers + D1"
        case .neonPostgres: return "Neon Postgres (Legacy)"
        }
    }
}

// MARK: - Batching & Wi-Fi Policy

public enum SyncBatchPolicy {
    /// Checks whether a background sync batch should run right now, respecting the 15–60 minute
    /// batch interval and optional Wi-Fi-only constraint.
    public static func shouldRunBatch(now: Date = Date(),
                                      lastSuccessAt: Date?,
                                      intervalMinutes: Int,
                                      wifiOnly: Bool) async -> Bool {
        let clampedMin = min(max(intervalMinutes, 15), 60)
        if let last = lastSuccessAt, now.timeIntervalSince(last) < Double(clampedMin * 60) {
            return false
        }
        if wifiOnly {
            return await isOnWiFi()
        }
        return true
    }

    private static func isOnWiFi() async -> Bool {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                monitor.cancel()
                let ok = path.status == .satisfied && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
                continuation.resume(returning: ok)
            }
            monitor.start(queue: DispatchQueue(label: "noop.sync.wifiCheck"))
        }
    }
}

// MARK: - Client-Side Encryption (AES-GCM) & Cold Telemetry Compression

public enum SyncCrypto {
    private static let keyService = "com.mishuTSC.noop.cloudsync"
    private static let keyAccount = "aes_gcm_key_v1"

    /// Retrieve or generate the device-local 256-bit AES-GCM key in Keychain.
    public static func loadOrCreateKey() throws -> SymmetricKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keyService,
            kSecAttrAccount as String: keyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
           let data = out as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }

        let newKey = SymmetricKey(size: .bits256)
        let raw = newKey.withUnsafeBytes { Data($0) }
        let add: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keyService,
            kSecAttrAccount as String: keyAccount,
            kSecValueData as String: raw,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        SecItemDelete(query as CFDictionary)
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw CloudSyncError.http(-1, "Keychain error saving encryption key (\(status))")
        }
        return newKey
    }

    public static func encrypt(_ plaintext: Data) throws -> Data {
        let key = try loadOrCreateKey()
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw CloudSyncError.http(-1, "AES-GCM seal produced empty payload")
        }
        return combined
    }

    public static func decrypt(_ combined: Data) throws -> Data {
        let key = try loadOrCreateKey()
        let box = try AES.GCM.SealedBox(combined: combined)
        return try AES.GCM.open(box, using: key)
    }

    /// Zlib-compress cold raw telemetry blobs before client-side encryption.
    public static func compress(_ data: Data) -> Data {
        guard !data.isEmpty else { return data }
        let destCapacity = max(64, data.count + 64)
        var dest = Data(count: destCapacity)
        let compressedSize = dest.withUnsafeMutableBytes { destPtr in
            data.withUnsafeBytes { srcPtr in
                guard let dst = destPtr.baseAddress?.assumingMemoryBound(to: UInt8.self),
                      let src = srcPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
                return compression_encode_buffer(dst, destCapacity, src, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard compressedSize > 0 else { return data }
        dest.count = compressedSize
        return dest
    }
}
