import Foundation
import WhoopProtocol

/// Post-exercise heart-rate recovery at 1 and 2 minutes after bout peak.
///
/// Standard HRR drop (peak − HR at +60s / +120s). Sparse strap cadence may yield nil.
/// Informational only — not diagnostic.
public enum PostExerciseHRR {

    public static let maxGapSec: Int = 30

    public struct BoutHRR: Equatable, Sendable {
        public let start: Int
        public let end: Int
        public let peakHr: Int
        public let hrr1Bpm: Double?
        public let hrr2Bpm: Double?
    }

    public static func measure(boutStart: Int, boutEnd: Int,
                               hr: [HRSample]) -> BoutHRR {
        let window = hr.filter { $0.ts >= boutStart && $0.ts <= boutEnd + 180 }
            .sorted { $0.ts < $1.ts }
        let bout = window.filter { $0.ts >= boutStart && $0.ts <= boutEnd }
        let peak = bout.map(\.bpm).max() ?? window.first?.bpm ?? 0
        let peakTs = bout.max(by: { $0.bpm < $1.bpm })?.ts ?? boutEnd
        let hr60 = interpolatedBpm(hr: window, targetTs: peakTs + 60)
        let hr120 = interpolatedBpm(hr: window, targetTs: peakTs + 120)
        let h1 = hr60.map { Double(peak - $0) }
        let h2 = hr120.map { Double(peak - $0) }
        return BoutHRR(start: boutStart, end: boutEnd, peakHr: peak, hrr1Bpm: h1, hrr2Bpm: h2)
    }

    public static func median(_ values: [Double]) -> Double? {
        let v = values.sorted()
        guard !v.isEmpty else { return nil }
        let m = v.count / 2
        if v.count % 2 == 1 { return v[m] }
        return (v[m - 1] + v[m]) / 2
    }

    static func interpolatedBpm(hr: [HRSample], targetTs: Int) -> Int? {
        guard !hr.isEmpty else { return nil }
        if let exact = hr.first(where: { $0.ts == targetTs }) { return exact.bpm }
        guard let hi = hr.firstIndex(where: { $0.ts >= targetTs }) else { return hr.last?.bpm }
        if hi == 0 { return hr[0].bpm }
        let lo = hi - 1
        let t0 = hr[lo].ts, t1 = hr[hi].ts
        if targetTs - t0 > maxGapSec || t1 - targetTs > maxGapSec { return nil }
        if t1 == t0 { return hr[lo].bpm }
        let f = Double(targetTs - t0) / Double(t1 - t0)
        return Int((Double(hr[lo].bpm) + f * Double(hr[hi].bpm - hr[lo].bpm)).rounded())
    }
}
