import XCTest
import GRDB
@testable import WhoopStore

final class MigrationTests: XCTestCase {
    func testInMemoryRunsMigrations() async throws {
        let store = try await WhoopStore.inMemory()
        let tables = try await store.tableNames()
        for t in ["device", "hrSample", "rrInterval", "event", "battery", "rawBatch"] {
            XCTAssertTrue(tables.contains(t), "missing table \(t)")
        }
    }

    func testFileInitRunsMigrations() async throws {
        let path = NSTemporaryDirectory() + "whoopstore-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try await WhoopStore(path: path)
        let tables = try await store.tableNames()
        XCTAssertTrue(tables.contains("hrSample"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
    }

    func testHrSamplePrimaryKeyIsDeviceIdTs() async throws {
        let store = try await WhoopStore.inMemory()
        let cols = try await store.primaryKeyColumns("hrSample")
        XCTAssertEqual(cols, ["deviceId", "ts"])
    }

    func testRrIntervalPrimaryKeyIncludesRrMs() async throws {
        let store = try await WhoopStore.inMemory()
        let cols = try await store.primaryKeyColumns("rrInterval")
        XCTAssertEqual(cols, ["deviceId", "ts", "rrMs"])
    }

    /// v5 adds a `synced` column to all 8 decoded tables.
    func testV5AddsSyncedColumnToDecodedTables() async throws {
        let store = try await WhoopStore.inMemory()
        for table in ["hrSample", "rrInterval", "event", "battery",
                      "spo2Sample", "skinTempSample", "respSample", "gravitySample"] {
            let cols = try await store.columnNamesForTest(table: table)
            XCTAssertTrue(cols.contains("synced"), "\(table) missing synced column")
        }
        XCTAssertEqual(WhoopStoreInfo.schemaVersion, 28)
    }

    /// v13 adds the `userEdited` flag to sleepSession (user-corrected wake times survive re-sync).
    func testV13AddsUserEditedColumnToSleepSession() async throws {
        let store = try await WhoopStore.inMemory()
        let cols = try await store.columnNamesForTest(table: "sleepSession")
        XCTAssertTrue(cols.contains("userEdited"), "sleepSession missing v13 userEdited column")
    }

    /// v14 adds `startTsAdjusted` (the user-corrected sleep onset; detected startTs stays the key).
    func testV14AddsStartTsAdjustedColumnToSleepSession() async throws {
        let store = try await WhoopStore.inMemory()
        let cols = try await store.columnNamesForTest(table: "sleepSession")
        XCTAssertTrue(cols.contains("startTsAdjusted"), "sleepSession missing v14 startTsAdjusted column")
    }

    /// v16 adds `peripheralId` to pairedDevice (stable per-strap BLE identity for multi-WHOOP support).
    func testV16AddsPeripheralIdColumnToPairedDevice() async throws {
        let store = try await WhoopStore.inMemory()
        let cols = try await store.columnNamesForTest(table: "pairedDevice")
        XCTAssertTrue(cols.contains("peripheralId"), "pairedDevice missing v16 peripheralId column")
    }

    func testV23AddsUpdatedAtAndTombstones() async throws {
        let store = try await WhoopStore.inMemory()
        for table in ["dailyMetric", "sleepSession", "journal", "workout", "appleDaily",
                      "metricSeries", "labMarker", "liveSession", "dayOwnership"] {
            let cols = try await store.columnNamesForTest(table: table)
            XCTAssertTrue(cols.contains("updatedAt"), "\(table) missing updatedAt")
            XCTAssertTrue(cols.contains("deletedAt"), "\(table) missing deletedAt")
        }
        let tables = try await store.tableNames()
        XCTAssertTrue(tables.contains("syncTombstone"))
        XCTAssertTrue(tables.contains("hrBucket"))
        XCTAssertTrue(tables.contains("signalQualityWindow"))
        XCTAssertEqual(WhoopStoreInfo.schemaVersion, 28)
    }

    func testV25AddsSignalQualityWindowTable() async throws {
        let store = try await WhoopStore.inMemory()
        let cols = try await store.columnNamesForTest(table: "signalQualityWindow")
        for c in ["deviceId", "windowStartTs", "quality", "artifactRatio", "coverage", "motionState", "algoVersion"] {
            XCTAssertTrue(cols.contains(c), "signalQualityWindow missing \(c)")
        }
        let pk = try await store.primaryKeyColumns("signalQualityWindow")
        XCTAssertEqual(pk, ["deviceId", "windowStartTs"])
    }

    func testV26AddsNightlyMetricTable() async throws {
        let store = try await WhoopStore.inMemory()
        let tables = try await store.tableNames()
        XCTAssertTrue(tables.contains("nightlyMetric"))
        let cols = try await store.columnNamesForTest(table: "nightlyMetric")
        for c in ["deviceId", "day", "nightStartTs", "aggregateQuality", "nCleanBins", "suppressedMetrics", "algoVersion"] {
            XCTAssertTrue(cols.contains(c), "nightlyMetric missing \(c)")
        }
        let pk = try await store.primaryKeyColumns("nightlyMetric")
        XCTAssertEqual(pk, ["deviceId", "day"])
        XCTAssertEqual(WhoopStoreInfo.schemaVersion, 29)
    }

    func testV27AddsTrainingLoadDayTable() async throws {
        let store = try await WhoopStore.inMemory()
        let tables = try await store.tableNames()
        XCTAssertTrue(tables.contains("trainingLoadDay"))
        let cols = try await store.columnNamesForTest(table: "trainingLoadDay")
        for c in ["deviceId", "day", "trimp", "strain100", "algoVersion", "breakdownJson"] {
            XCTAssertTrue(cols.contains(c), "trainingLoadDay missing \(c)")
        }
        let pk = try await store.primaryKeyColumns("trainingLoadDay")
        XCTAssertEqual(pk, ["deviceId", "day"])
        XCTAssertEqual(WhoopStoreInfo.schemaVersion, 29)
    }

    func testV28AddsActivityDayTable() async throws {
        let store = try await WhoopStore.inMemory()
        let tables = try await store.tableNames()
        XCTAssertTrue(tables.contains("activityDay"))
        let cols = try await store.columnNamesForTest(table: "activityDay")
        for c in ["deviceId", "day", "stepsQuality", "workoutsJson", "algoVersion", "energyMethod"] {
            XCTAssertTrue(cols.contains(c), "activityDay missing \(c)")
        }
        let pk = try await store.primaryKeyColumns("activityDay")
        XCTAssertEqual(pk, ["deviceId", "day"])
    }

    func testV29AddsHealthFlagTables() async throws {
        let store = try await WhoopStore.inMemory()
        let tables = try await store.tableNames()
        XCTAssertTrue(tables.contains("healthFlagDay"))
        XCTAssertTrue(tables.contains("cyclePrivate"))
        let cols = try await store.columnNamesForTest(table: "healthFlagDay")
        for c in ["deviceId", "day", "flagsJson", "anomalyCusum", "algoVersion"] {
            XCTAssertTrue(cols.contains(c), "healthFlagDay missing \(c)")
        }
        XCTAssertEqual(WhoopStoreInfo.schemaVersion, 29)
    }
}
