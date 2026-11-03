import XCTest
@testable import StrandAnalytics

final class RRArtifactCorrectorTests: XCTestCase {

    /// Steady 800 ms series with injected artifacts and known labels for detection metrics.
    func testSyntheticDetectionAccuracyReport() {
        let baseline = 800.0
        var rr = (0..<220).map { _ in baseline + Double.random(in: -20...20, using: &Self.rng) }

        var ectopicTruth: Set<Int> = []
        var missedTruth: Set<Int> = []
        var extraTruth: Set<Int> = []

        for idx in [40, 90, 140] {
            rr[idx] = baseline * 0.55
            ectopicTruth.insert(idx)
        }
        for idx in [60, 120] {
            rr[idx] = baseline * 2.05
            missedTruth.insert(idx)
        }
        for idx in [170, 171] {
            rr[idx] = baseline * 0.48
            extraTruth.insert(idx)
        }
        extraTruth.insert(171)

        let det = RRArtifactCorrector.detect(rr)
        let predicted = det.allArtifactIndices

        func score(truth: Set<Int>, predicted: Set<Int>) -> (prec: Double, rec: Double, f1: Double) {
            let tp = truth.intersection(predicted).count
            let prec = predicted.isEmpty ? 0 : Double(tp) / Double(predicted.count)
            let rec = truth.isEmpty ? 0 : Double(tp) / Double(truth.count)
            let f1 = (prec + rec) > 0 ? 2 * prec * rec / (prec + rec) : 0
            return (prec, rec, f1)
        }

        let allTruth = ectopicTruth.union(missedTruth).union(extraTruth)
        let ect = score(truth: ectopicTruth, predicted: predicted)
        let miss = score(truth: missedTruth, predicted: predicted)
        let ext = score(truth: extraTruth, predicted: predicted)
        let overall = score(truth: allTruth, predicted: predicted)

        let report = """
        LT2019 synthetic detection (n=\(rr.count) beats):
          ectopic  P=\(String(format: "%.2f", ect.prec)) R=\(String(format: "%.2f", ect.rec)) F1=\(String(format: "%.2f", ect.f1))
          missed   P=\(String(format: "%.2f", miss.prec)) R=\(String(format: "%.2f", miss.rec)) F1=\(String(format: "%.2f", miss.f1))
          extra    P=\(String(format: "%.2f", ext.prec)) R=\(String(format: "%.2f", ext.rec)) F1=\(String(format: "%.2f", ext.f1))
          overall  P=\(String(format: "%.2f", overall.prec)) R=\(String(format: "%.2f", overall.rec)) F1=\(String(format: "%.2f", overall.f1))
        """
        print(report)

        XCTAssertGreaterThanOrEqual(ect.rec, 0.85, report)
        XCTAssertGreaterThanOrEqual(miss.rec, 0.85, report)
        XCTAssertGreaterThanOrEqual(overall.rec, 0.80, report)
    }

    func testCorrect_producesCorrectedSeriesAndLabels() {
        var rr = Array(repeating: 800.0, count: 30)
        rr[15] = 1600
        let res = RRArtifactCorrector.correct(rr, iterative: true)
        XCTAssertEqual(res.nInput, 30)
        XCTAssertNotEqual(res.inputLabels[15], .normal)
        XCTAssertFalse(res.correctedRR.isEmpty)
        XCTAssertLessThan(res.correctedRR.max() ?? 0, 1200)
    }

    func testRangeFilter_edges() {
        XCTAssertEqual(RRArtifactCorrector.rangeFilter([250, 800, 2500]), [800])
    }

    private static var rng: LCG = LCG(seed: 42)
}

/// Deterministic PRNG for reproducible synthetic series.
private struct LCG: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = 6364136223846793005 &* state &+ 1
        return state
    }
}

extension Double {
    fileprivate static func random(in range: ClosedRange<Double>, using generator: inout LCG) -> Double {
        let u = Double(generator.next() % 10_000) / 10_000.0
        return range.lowerBound + u * (range.upperBound - range.lowerBound)
    }
}
