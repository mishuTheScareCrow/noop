import XCTest
import WhoopProtocol
import WhoopStore
@testable import StrandAnalytics

final class NightlyPhysiologyIndexerTests: XCTestCase {

    func testRefreshPersistsNightlyMetric() async throws {
        let store = try await WhoopStore.inMemory()
        let deviceId = "my-whoop"
        let t0 = 1_700_000_000
        let end = t0 + 3600
        for i in 0..<3600 {
            try await store.insert(
                Streams(hr: [HRSample(ts: t0 + i, bpm: 60)],
                      rr: [RRInterval(ts: t0 + i, rrMs: 800)]),
                deviceId: deviceId
            )
        }
        _ = try await SignalQualityIndexer.refreshSignalQualityWindows(
            store: store, deviceId: deviceId, from: t0, to: end
        )
        let result = try await NightlyPhysiologyIndexer.refreshNightlyMetric(
            store: store,
            deviceId: deviceId,
            day: "2023-11-15",
            nightStartTs: t0,
            nightEndTs: end
        )
        XCTAssertNotNil(result.restingHrBpm)
        let row = try await store.nightlyMetric(deviceId: deviceId, day: "2023-11-15")
        XCTAssertNotNil(row)
        XCTAssertEqual(row?.restingHrBpm, result.restingHrBpm)
    }
}
