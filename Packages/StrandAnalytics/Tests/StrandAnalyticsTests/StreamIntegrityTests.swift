import XCTest
import WhoopProtocol
@testable import StrandAnalytics

final class StreamIntegrityTests: XCTestCase {

    func testNormalizeTimestamps_dedupesAndFlagsGap() {
        // 1 Hz then 20 s dropout → gap before last sample.
        let ts = [100, 101, 102, 122]
        let norm = StreamIntegrity.normalizeTimestamps(ts, gapMultiplier: 3, minGapSec: 5)
        XCTAssertEqual(norm.samples, [100, 101, 102, 122])
        XCTAssertFalse(norm.flags[0].hasGapBefore)
        XCTAssertTrue(norm.flags[3].hasGapBefore)
    }

    func testNormalizeTimestamps_duplicateTs() {
        let norm = StreamIntegrity.normalizeTimestamps([10, 10, 11])
        XCTAssertEqual(norm.samples, [10, 11])
        XCTAssertTrue(norm.flags.contains(where: \.isDuplicate))
    }

    func testNormalizeHRSamples_outOfOrderFlag() {
        let hr = [HRSample(ts: 5, bpm: 60), HRSample(ts: 3, bpm: 62)]
        let norm = StreamIntegrity.normalizeHRSamples(hr)
        XCTAssertEqual(norm.samples.map(\.ts), [3, 5])
        XCTAssertFalse(norm.flags[0].isOutOfOrder)
    }

    func testNormalizeRRIntervals_naturalKeyDedupe() {
        let rr = [
            RRInterval(ts: 1, rrMs: 800),
            RRInterval(ts: 1, rrMs: 800),
            RRInterval(ts: 1, rrMs: 820),
        ]
        let norm = StreamIntegrity.normalizeRRIntervals(rr)
        XCTAssertEqual(norm.samples.count, 2)
        XCTAssertTrue(norm.flags[0].isDuplicate)
    }

    func testMedianPositiveGap() {
        let g = StreamIntegrity.medianPositiveGap([0, 1, 2, 3, 4])
        XCTAssertEqual(g, 1.0, accuracy: 1e-9)
    }
}
