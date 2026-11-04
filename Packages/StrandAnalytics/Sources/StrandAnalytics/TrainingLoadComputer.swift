import Foundation
import WhoopProtocol

/// One-day training-load bundle for shadow persistence.
public enum TrainingLoadComputer {

    public struct Input: Sendable {
        public let day: String
        public let hr: [HRSample]
        public let gravity: [GravitySample]
        public let profile: UserProfile
        public let restingHR: Double
        public let hrMaxOverride: Int
        public var hrMaxState: AdaptiveHRMaxState
        public let trimpMethod: TrimpMethodPreference
        public let muscularLoadEnabled: Bool
        public var loadState: BanisterFitnessFatigue.LoadState
        public let liveStrain100: Double?
        public let workouts: [ExerciseSession]

        public init(day: String, hr: [HRSample], gravity: [GravitySample],
                    profile: UserProfile, restingHR: Double, hrMaxOverride: Int,
                    hrMaxState: AdaptiveHRMaxState, trimpMethod: TrimpMethodPreference,
                    muscularLoadEnabled: Bool,
                    loadState: BanisterFitnessFatigue.LoadState,
                    liveStrain100: Double?, workouts: [ExerciseSession]) {
            self.day = day; self.hr = hr; self.gravity = gravity
            self.profile = profile; self.restingHR = restingHR
            self.hrMaxOverride = hrMaxOverride; self.hrMaxState = hrMaxState
            self.trimpMethod = trimpMethod; self.muscularLoadEnabled = muscularLoadEnabled
            self.loadState = loadState; self.liveStrain100 = liveStrain100
            self.workouts = workouts
        }
    }

    public static func compute(_ input: Input) -> TrainingLoadDayResult? {
        let tanaka = StrainScorer.tanakaHRmax(age: input.profile.age)
        var hrState = AdaptiveHRMaxEstimator.foldDay(
            state: input.hrMaxState, day: input.day, hr: input.hr,
            restingHR: input.restingHR, tanakaBpm: tanaka)
        let eff = AdaptiveHRMaxEstimator.effectiveHRmax(
            age: input.profile.age, overrideBpm: input.hrMaxOverride, state: hrState)

        guard let detail = StrainScorer.computeDetail(
            input.hr, maxHR: eff.bpm, restingHR: input.restingHR,
            method: input.trimpMethod.strainScorerMethod, sex: input.profile.sex) else { return nil }

        var loadState = input.loadState
        loadState = BanisterFitnessFatigue.step(state: loadState, trimp: detail.trimp)

        var workoutRows: [WorkoutLoadContribution] = []
        var hrr1s: [Double] = []
        var hrr2s: [Double] = []
        var muscularBouts: [MuscularLoadExperimental.Result] = []

        for w in input.workouts {
            let seg = input.hr.filter { $0.ts >= w.start && $0.ts <= w.end }
            let wDetail = StrainScorer.computeDetail(
                seg, maxHR: eff.bpm, restingHR: input.restingHR,
                method: input.trimpMethod.strainScorerMethod, sex: input.profile.sex)
            let share = detail.trimp > 0 ? (wDetail?.trimp ?? 0) / detail.trimp : 0
            let sShare = detail.strain100 > 0 ? (wDetail?.strain100 ?? 0) / detail.strain100 : 0
            let hrr = PostExerciseHRR.measure(boutStart: w.start, boutEnd: w.end, hr: input.hr)
            if let h1 = hrr.hrr1Bpm { hrr1s.append(h1) }
            if let h2 = hrr.hrr2Bpm { hrr2s.append(h2) }
            if input.muscularLoadEnabled,
               let m = MuscularLoadExperimental.estimate(gravity: input.gravity,
                                                         boutStart: w.start, boutEnd: w.end) {
                muscularBouts.append(m)
            }
            workoutRows.append(WorkoutLoadContribution(
                start: w.start, end: w.end, trimpShare: share, strainShare: sShare,
                zoneMinutes: wDetail?.zoneMinutes ?? [], hrr1Bpm: hrr.hrr1Bpm, hrr2Bpm: hrr.hrr2Bpm,
                avgHr: w.avgHR, peakHr: w.peakHR))
        }

        let (muscIdx, muscQ) = input.muscularLoadEnabled
            ? MuscularLoadExperimental.dayIndex(from: muscularBouts)
            : (nil, nil)

        let delta = input.liveStrain100.map { detail.strain100 - $0 }
        let breakdown = EffortLoadBreakdown(
            hrMaxUsed: eff.bpm, hrMaxSource: eff.source,
            trimpMethod: input.trimpMethod.rawValue,
            trimp: detail.trimp, strain100: detail.strain100, strain21: detail.strain21,
            zoneMinutes: detail.zoneMinutes, workouts: workoutRows,
            ctl: loadState.ctl, atl: loadState.atl, tsb: loadState.tsb,
            acwrEwma: loadState.acwrEwma,
            hrr1Median: PostExerciseHRR.median(hrr1s),
            hrr2Median: PostExerciseHRR.median(hrr2s),
            muscularLoadExperimental: muscIdx, muscularLoadQuality: muscQ,
            liveStrain100: input.liveStrain100, deltaVsLive: delta)

        let quality = detail.scorable ? min(1, Double(detail.sampleCount) / Double(StrainScorer.minReadings)) : 0.3

        return TrainingLoadDayResult(
            day: input.day, trimp: detail.trimp, strain100: detail.strain100, strain21: detail.strain21,
            trimpMethod: input.trimpMethod.rawValue, hrMaxUsed: eff.bpm, hrMaxSource: eff.source,
            ctl: loadState.ctl, atl: loadState.atl, tsb: loadState.tsb, acwrEwma: loadState.acwrEwma,
            hrr1Median: breakdown.hrr1Median, hrr2Median: breakdown.hrr2Median,
            muscularLoadExperimental: muscIdx, aggregateQuality: quality,
            breakdown: breakdown, algoVersion: TrainingLoadAlgo.ALGO_VERSION,
            hrMaxState: hrState, loadState: loadState)
    }
}
