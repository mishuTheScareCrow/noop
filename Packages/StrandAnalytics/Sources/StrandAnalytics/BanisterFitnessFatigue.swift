import Foundation

/// Banister impulse–response training load (CTL / ATL / TSB) on daily TRIMP.
///
/// Discrete EWMA with τ_a = 7 d (acute) and τ_c = 42 d (chronic). References: Banister 1991;
/// standard sports-science CTL/ATL/TSB usage (informational only).
public enum BanisterFitnessFatigue {

    public static let tauAcuteDays: Double = 7
    public static let tauChronicDays: Double = 42
    public static let minChronicDays: Int = 14
    public static let ctlEpsilon: Double = 1e-6

    public struct LoadState: Equatable, Sendable {
        public var atl: Double
        public var ctl: Double
        public var daysSeen: Int

        public init(atl: Double = 0, ctl: Double = 0, daysSeen: Int = 0) {
            self.atl = atl; self.ctl = ctl; self.daysSeen = daysSeen
        }

        public var tsb: Double { ctl - atl }

        public var acwrEwma: Double? {
            guard daysSeen >= minChronicDays, ctl > ctlEpsilon else { return nil }
            return atl / ctl
        }
    }

    public struct DayLoad: Equatable, Sendable {
        public let day: String
        public let trimp: Double
        public let atl: Double
        public let ctl: Double
        public let tsb: Double
        public let acwrEwma: Double?
    }

    private static var kAcute: Double { 1 - exp(-1 / tauAcuteDays) }
    private static var kChronic: Double { 1 - exp(-1 / tauChronicDays) }

    /// Fold one day's TRIMP into load state.
    public static func step(state: LoadState, trimp: Double) -> LoadState {
        var s = state
        s.atl = s.atl + (trimp - s.atl) * kAcute
        s.ctl = s.ctl + (trimp - s.ctl) * kChronic
        s.daysSeen += 1
        return s
    }

    /// Process ordered days (oldest first).
    public static func reduce(days: [(day: String, trimp: Double)],
                              initial: LoadState = LoadState()) -> ([DayLoad], LoadState) {
        var state = initial
        var out: [DayLoad] = []
        for (day, trimp) in days {
            state = step(state: state, trimp: trimp)
            out.append(DayLoad(day: day, trimp: trimp, atl: state.atl, ctl: state.ctl,
                               tsb: state.tsb, acwrEwma: state.acwrEwma))
        }
        return (out, state)
    }
}
