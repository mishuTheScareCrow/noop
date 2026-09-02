import XCTest
@testable import StrandSync

final class CloudSyncSettingsTests: XCTestCase {
    func testDisabledByDefault() {
        XCTAssertFalse(UserDefaults.standard.bool(forKey: CloudSyncSettings.enabledKey))
    }

    func testNotConfiguredWithoutURL() {
        let previous = UserDefaults.standard.string(forKey: CloudSyncSettings.baseURLKey)
        UserDefaults.standard.removeObject(forKey: CloudSyncSettings.baseURLKey)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: CloudSyncSettings.baseURLKey)
            } else {
                UserDefaults.standard.removeObject(forKey: CloudSyncSettings.baseURLKey)
            }
        }
        XCTAssertNil(CloudSyncSettings.baseURL)
    }
}
