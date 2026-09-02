import XCTest
import WhoopProtocol
@testable import WhoopStore

final class CloudSyncRoundTripTests: XCTestCase {
    func testFetchAndApplyDailyMetric() async throws {
        let a = try await WhoopStore.inMemory()
        let b = try await WhoopStore.inMemory()
        let day = DailyMetric(day: "2026-09-01", totalSleepMin: 420, efficiency: 0.9,
                              deepMin: 80, remMin: 90, lightMin: 250, disturbances: 2,
                              restingHr: 52, avgHrv: 64, recovery: 71, strain: 12,
                              exerciseCount: 1)
        _ = try await a.upsertDailyMetrics([day], deviceId: "my-whoop")
        let delta = try await a.fetchCloudDelta(since: 0)
        XCTAssertEqual(delta.dailyMetrics.count, 1)
        try await b.applyCloudDelta(delta)
        let got = try await b.dailyMetrics(deviceId: "my-whoop", from: "2026-09-01", to: "2026-09-01")
        XCTAssertEqual(got.first?.recovery, 71)
        XCTAssertEqual(got.first?.strain, 12)
    }

    func testUserEditedSleepWinsOverRemoteRecompute() async throws {
        let store = try await WhoopStore.inMemory()
        let edited = CachedSleepSession(startTs: 1_000, endTs: 2_000, efficiency: 0.8,
                                        restingHr: 50, avgHrv: 60, stagesJSON: nil,
                                        userEdited: true, startTsAdjusted: 1_100)
        _ = try await store.upsertSleepSessions([edited], deviceId: "my-whoop")
        let remote = CloudSyncDelta(
            since: 0, until: Int(Date().timeIntervalSince1970) + 10,
            sleepSessions: [
                CloudSleepSession(deviceId: "my-whoop",
                                  updatedAt: Int(Date().timeIntervalSince1970) + 50,
                                  session: CachedSleepSession(startTs: 1_000, endTs: 1_800,
                                                              efficiency: 0.5, restingHr: 50,
                                                              avgHrv: 60, stagesJSON: nil,
                                                              userEdited: false))
            ])
        try await store.applyCloudDelta(remote)
        let sessions = try await store.sleepSessions(deviceId: "my-whoop", from: 0, to: 10_000, limit: 10)
        XCTAssertEqual(sessions.first?.endTs, 2_000)
        XCTAssertEqual(sessions.first?.userEdited, true)
    }

    func testRefreshHrBuckets() async throws {
        let store = try await WhoopStore.inMemory()
        var streams = Streams()
        streams.hr = [HRSample(ts: 1_700_000_000, bpm: 60),
                      HRSample(ts: 1_700_000_010, bpm: 80)]
        _ = try await store.insert(streams, deviceId: "my-whoop")
        _ = try await store.refreshHrBuckets(deviceId: "my-whoop", from: 1_700_000_000, to: 1_700_000_300)
        let buckets = try await store.persistedHrBuckets(deviceId: "my-whoop", from: 0, to: 2_000_000_000)
        XCTAssertEqual(buckets.count, 1)
        XCTAssertEqual(buckets[0].bpm, 70, accuracy: 0.01)
    }
}
