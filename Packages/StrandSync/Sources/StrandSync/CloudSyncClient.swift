import Foundation
import Security
import WhoopStore

/// Preferences + Keychain token for the personal Neon sync API.
public enum CloudSyncSettings {
    public static let baseURLKey = "cloudSync.baseURL"
    public static let enabledKey = "cloudSync.enabled"
    public static let lastErrorKey = "cloudSync.lastError"
    public static let lastSuccessKey = "cloudSync.lastSuccess"
    public static let appleUserKey = "cloudSync.appleUser"
    public static let providerKindKey = "cloudSync.providerKind"
    public static let wifiOnlyKey = "cloudSync.wifiOnly"
    public static let batchIntervalMinutesKey = "cloudSync.batchIntervalMinutes"

    private static let tokenService = "com.mishuTSC.noop.cloudsync"
    private static let tokenAccount = "jwt"

    public static var baseURL: URL? {
        get {
            guard let s = UserDefaults.standard.string(forKey: baseURLKey),
                  let u = URL(string: s), !s.isEmpty else { return nil }
            return u
        }
        set { UserDefaults.standard.set(newValue?.absoluteString, forKey: baseURLKey) }
    }

    public static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    public static var providerKind: SyncTargetKind {
        get {
            guard let raw = UserDefaults.standard.string(forKey: providerKindKey),
                  let kind = SyncTargetKind(rawValue: raw) else { return .cloudflareD1 }
            return kind
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: providerKindKey) }
    }

    public static var wifiOnly: Bool {
        get { UserDefaults.standard.object(forKey: wifiOnlyKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: wifiOnlyKey) }
    }

    public static var batchIntervalMinutes: Int {
        get {
            let v = UserDefaults.standard.object(forKey: batchIntervalMinutesKey) as? Int ?? 30
            return min(max(v, 15), 60)
        }
        set { UserDefaults.standard.set(min(max(newValue, 15), 60), forKey: batchIntervalMinutesKey) }
    }

    public static var appleUserID: String? {
        get { UserDefaults.standard.string(forKey: appleUserKey) }
        set { UserDefaults.standard.set(newValue, forKey: appleUserKey) }
    }

    public static var lastError: String? {
        get { UserDefaults.standard.string(forKey: lastErrorKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastErrorKey) }
    }

    public static var lastSuccessAt: Date? {
        get {
            let t = UserDefaults.standard.double(forKey: lastSuccessKey)
            return t > 0 ? Date(timeIntervalSince1970: t) : nil
        }
        set { UserDefaults.standard.set(newValue?.timeIntervalSince1970 ?? 0, forKey: lastSuccessKey) }
    }

    public static func saveToken(_ token: String) {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService,
            kSecAttrAccount as String: tokenAccount,
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    public static func token() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService,
            kSecAttrAccount as String: tokenAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func clearSession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: tokenService,
            kSecAttrAccount as String: tokenAccount,
        ]
        SecItemDelete(query as CFDictionary)
        appleUserID = nil
        isEnabled = false
        lastError = nil
    }
}

public struct CloudAuthResponse: Codable, Sendable {
    public var token: String
    public var userId: String
}

/// Talks to the personal Neon sync API (legacy SyncProvider). Neon credentials never leave the server.
public actor CloudSyncClient: SyncProvider {
    public nonisolated let id = "neon_postgres"
    public nonisolated let displayName = "Neon Postgres (Legacy)"
    public init() {}

    public func exchangeAppleIdentityToken(_ identityToken: String) async throws -> CloudAuthResponse {
        guard let base = CloudSyncSettings.baseURL else {
            throw CloudSyncError.notConfigured
        }
        var req = URLRequest(url: base.appendingPathComponent("v1/auth/apple"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(["identityToken": identityToken])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudSyncError.http((resp as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8))
        }
        return try JSONDecoder().decode(CloudAuthResponse.self, from: data)
    }

    public func push(_ delta: CloudSyncDelta) async throws {
        _ = try await send(path: "v1/sync/push", method: "POST", body: delta)
    }

    public func pull(since: Int) async throws -> CloudSyncDelta {
        guard let base = CloudSyncSettings.baseURL else { throw CloudSyncError.notConfigured }
        var comps = URLComponents(url: base.appendingPathComponent("v1/sync/pull"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "since", value: String(since))]
        var req = URLRequest(url: comps.url!)
        req.httpMethod = "GET"
        try authorize(&req)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudSyncError.http((resp as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8))
        }
        return try JSONDecoder().decode(CloudSyncDelta.self, from: data)
    }

    private func send<T: Encodable>(path: String, method: String, body: T) async throws -> Data {
        guard let base = CloudSyncSettings.baseURL else { throw CloudSyncError.notConfigured }
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try authorize(&req)
        req.httpBody = try JSONEncoder().encode(body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudSyncError.http((resp as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8))
        }
        return data
    }

    private func authorize(_ req: inout URLRequest) throws {
        guard let token = CloudSyncSettings.token() else { throw CloudSyncError.notSignedIn }
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
}

public enum CloudSyncError: Error, LocalizedError {
    case notConfigured
    case notSignedIn
    case http(Int, String?)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "Set the sync API URL in Cloud Sync first."
        case .notSignedIn: return "Sign in with Apple to sync."
        case .http(let code, let body): return "Sync failed (\(code)): \(body ?? "")"
        }
    }
}
