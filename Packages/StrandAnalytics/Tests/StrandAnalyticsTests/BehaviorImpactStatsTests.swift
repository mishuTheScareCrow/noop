import XCTest
@testable import StrandAnalytics

final class BehaviorImpactStatsTests: XCTestCase {

    func testDisplayGate() {
        XCTAssertFalse(BehaviorImpactStats.meetsDisplayGate(nWith: 7, nWithout: 10))
        XCTAssertTrue(BehaviorImpactStats.meetsDisplayGate(nWith: 8, nWithout: 8))
    }

    func testBootstrapCIContainsTrueDelta() {
        let with = (0..<12).map { 70.0 + Double($0) }
        let without = (0..<12).map { 80.0 + Double($0) * 0.1 }
        let ci = BehaviorImpactStats.bootstrapDeltaCI(with: with, without: without)!
        XCTAssertLessThan(ci.low, -5)
        XCTAssertGreaterThan(ci.high, -15)
    }

    func testSpearmanMonotonic() {
        let xs = (0..<20).map { Double($0 % 2) }
        let ys = (0..<20).map { $0 % 2 == 0 ? 10.0 : 5.0 }
        let rho = BehaviorImpactStats.spearman(xs, ys)!
        XCTAssertGreaterThan(rho, 0.9)
    }
}
