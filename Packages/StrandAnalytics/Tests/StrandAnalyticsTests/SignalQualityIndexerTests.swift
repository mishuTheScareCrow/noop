import XCTest
import WhoopProtocol
import WhoopStore
@testable import StrandAnalytics

final class SignalQualityIndexerTests: XCTestCase {

    func testRefreshPersistsWindows() async throws {
        let store = try await WhoopStore.inMemory()
        let deviceId = "my-whoop"
        let t0 = 1_700_000_000
        for i in 0..<30 {
            try await store.insert(
                Streams(hr: [HRSample(ts: t0 + i, bpm: 60)],
                      rr: [RRInterval(ts: t0 + i, rrMs: 800)]),
                deviceId: deviceId
            )
        }
        let grav = (0..<10).map { GravitySample(ts: t0 + $0 * 3, x: 0, y: 0, z: 1) }
        try await store.insert(Streams(gravity: grav), deviceId: deviceId)

        _ = try await SignalQualityIndexer.refreshSignalQualityWindows(
            store: store, deviceId: deviceId, from: t0, to: t0 + 29
        )
        let rows = try await store.signalQualityWindows(deviceId: deviceId, from: t0, to: t0 + 60)
        XCTAssertFalse(rows.isEmpty)
        XCTAssertGreaterThan(rows[0].quality, 0)
        XCTAssertLessThanOrEqual(rows[0].quality, 1)
    }
}
