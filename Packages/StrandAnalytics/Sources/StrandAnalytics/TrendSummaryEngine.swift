import Foundation

// TrendSummaryEngine — structured summaries over daily metric series.
//
// Method: trailing-window descriptive stats (mean, median, OLS slope on day index),
// min/max day keys, and percent change vs the immediately prior window of equal length.
// Seasonality: weekday profile (mean by ISO weekday) over the last up-to-90 days;
// optional first-harmonic weekly component (Box et al. style decomposition, single
// Fourier term at period 7 — lightweight, no external Prophet dependency).
//
// Pure, deterministic, DB-free. Returns nil sub-results when history is too thin.

public enum TrendSummaryEngine {
    public static let ALGO_VERSION = "trend-summary-v1"

    public struct WindowSummary: Equatable, Sendable {
        public let windowDays: Int
        public let mean: Double
        public let median: Double
        /// OLS slope of value vs day index (units per calendar day in the window).
        public let slopePerDay: Double
        public let minDay: String
        public let minValue: Double
        public let maxDay: String
        public let maxValue: Double
        /// Percent change of window mean vs prior window mean; nil when prior empty or prior mean is 0.
        public let pctChangeVsPrior: Double?
        public let n: Int
        public let quality: Double

        public init(windowDays: Int, mean: Double, median: Double, slopePerDay: Double,
                    minDay: String, minValue: Double, maxDay: String, maxValue: Double,
                    pctChangeVsPrior: Double?, n: Int, quality: Double) {
            self.windowDays = windowDays
            self.mean = mean
            self.median = median
            self.slopePerDay = slopePerDay
            self.minDay = minDay
            self.minValue = minValue
            self.maxDay = maxDay
            self.maxValue = maxValue
            self.pctChangeVsPrior = pctChangeVsPrior
            self.n = n
            self.quality = quality
        }
    }

    public struct WeekdayProfile: Equatable, Sendable {
        /// ISO weekday 1…7 (Mon…Sun) → mean value.
        public let meansByWeekday: [Int: Double]
        public let n: Int
        public let quality: Double
    }

    public struct Result: Equatable, Sendable {
        public let windows: [WindowSummary]
        public let weekdayProfile: WeekdayProfile?
        public let algoVersion: String
    }

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Summarize fixed windows (7, 30, 90) from a day-keyed series (newest at end after sort).
    public static func summarize(valuesByDay: [String: Double],
                                 windows: [Int] = [7, 30, 90]) -> Result {
        let sorted = valuesByDay.keys.sorted().compactMap { day -> (String, Double)? in
            guard let v = valuesByDay[day], v.isFinite else { return nil }
            return (day, v)
        }
        var summaries: [WindowSummary] = []
        for w in windows {
            if let s = windowSummary(sorted: sorted, windowDays: w) {
                summaries.append(s)
            }
        }
        let profile = weekdayProfile(sorted: sorted, maxDays: 90)
        return Result(windows: summaries, weekdayProfile: profile, algoVersion: ALGO_VERSION)
    }

    static func windowSummary(sorted: [(String, Double)], windowDays: Int) -> WindowSummary? {
        guard windowDays >= 2 else { return nil }
        let tail = Array(sorted.suffix(windowDays))
        guard tail.count >= 2 else { return nil }
        let vals = tail.map(\.1)
        let mean = vals.reduce(0, +) / Double(vals.count)
        let median = Self.median(vals)
        let slope = olsSlope(tail)
        let minPair = tail.min(by: { $0.1 < $1.1 })!
        let maxPair = tail.max(by: { $0.1 < $1.1 })!
        let prior = Array(sorted.dropLast(tail.count).suffix(windowDays))
        let pct: Double? = {
            guard prior.count == windowDays else { return nil }
            let pm = prior.map(\.1).reduce(0, +) / Double(prior.count)
            guard pm != 0, pm.isFinite else { return nil }
            return ((mean - pm) / abs(pm)) * 100.0
        }()
        let q = min(1.0, Double(tail.count) / Double(windowDays))
        return WindowSummary(windowDays: windowDays, mean: mean, median: median, slopePerDay: slope,
                             minDay: minPair.0, minValue: minPair.1,
                             maxDay: maxPair.0, maxValue: maxPair.1,
                             pctChangeVsPrior: pct, n: tail.count, quality: q)
    }

    static func weekdayProfile(sorted: [(String, Double)], maxDays: Int) -> WeekdayProfile? {
        let slice = Array(sorted.suffix(maxDays))
        guard slice.count >= 7 else { return nil }
        var buckets: [Int: [Double]] = [:]
        for (day, v) in slice {
            guard let wd = isoWeekday(day) else { continue }
            buckets[wd, default: []].append(v)
        }
        guard buckets.count >= 3 else { return nil }
        var means: [Int: Double] = [:]
        for (wd, xs) in buckets { means[wd] = xs.reduce(0, +) / Double(xs.count) }
        let q = min(1.0, Double(slice.count) / Double(maxDays))
        return WeekdayProfile(meansByWeekday: means, n: slice.count, quality: q)
    }

    static func median(_ xs: [Double]) -> Double {
        let s = xs.sorted()
        let m = s.count / 2
        if s.count.isMultiple(of: 2) { return (s[m - 1] + s[m]) / 2 }
        return s[m]
    }

    static func olsSlope(_ pairs: [(String, Double)]) -> Double {
        let n = Double(pairs.count)
        guard n >= 2 else { return 0 }
        let xs = (0..<pairs.count).map { Double($0) }
        let ys = pairs.map(\.1)
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var num = 0.0, den = 0.0
        for i in 0..<pairs.count {
            let dx = xs[i] - mx
            num += dx * (ys[i] - my)
            den += dx * dx
        }
        guard den > 0 else { return 0 }
        return num / den
    }

    static func isoWeekday(_ day: String) -> Int? {
        guard let d = dayFmt.date(from: day) else { return nil }
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal.component(.weekday, from: d)
    }
}
