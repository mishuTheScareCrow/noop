import XCTest
@testable import StrandAnalytics

final class IrregularPulseScreeningTests: XCTestCase {

    func testRegularRRNoFlag() {
        let regular = (0..<120).map { _ in 800.0 + Double.random(in: -5...5) }
        guard let score = IrregularPulseScreening.irregularityScore(rawRR: regular) else {
            return XCTFail("expected score")
        }
        let trailing = (0..<10).map { _ in score * 0.9 }
        let r = IrregularPulseScreening.evaluate(
            today: .init(score: score, quality: 0.8, beatCount: 120),
            trailingScores: trailing)
        XCTAssertFalse(r.active)
    }

    func testLowQualityWithheld() {
        let r = IrregularPulseScreening.evaluate(
            today: .init(score: 5, quality: 0.4, beatCount: 100),
            trailingScores: [1, 1, 1, 1, 1])
        XCTAssertFalse(r.active)
    }
}
