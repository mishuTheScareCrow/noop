import Foundation
import WhoopProtocol

/// Shadow energy estimation: Keytel et al. (2005) active HR, Mifflin–St Jeor or Katch-McArdle BMR,
/// Compendium MET fallback when profile or HR is insufficient.
///
/// APPROXIMATE — informational only, not medical advice.
public enum EnergyEstimator {

    public static let ALGO_VERSION = 1

    public enum Method: String, Sendable {
        case keytel = "keytel"
        case metFallback = "met_fallback"
        case withheld = "withheld"
    }

    public struct DayEnergy: Equatable, Sendable {
        public let activeKcal: Double?
        public let bmrKcal: Double?
        public let totalKcal: Double?
        public let quality: Double
        public let method: Method
    }

    public struct BoutEnergy: Equatable, Sendable {
        public let kcal: Double?
        public let quality: Double
        public let method: Method
    }

    // Compendium MET defaults (approximate)
    static let metWalk = 3.5
    static let metRun = 8.0
    static let metCycle = 7.5
    static let metOther = 4.0

    public static func mifflinStJeorBMR(weightKg: Double, heightCm: Double, age: Double, sex: String) -> Double {
        let h = heightCm
        switch sex.lowercased() {
        case "female":
            return 10 * weightKg + 6.25 * h - 5 * age - 161
        default:
            return 10 * weightKg + 6.25 * h - 5 * age + 5
        }
    }

    public static func katchMcArdleBMR(weightKg: Double, bodyFatPct: Double) -> Double {
        let lbm = weightKg * (1.0 - min(max(bodyFatPct, 0), 60) / 100.0)
        return 370 + 21.6 * lbm
    }

    public static func dailyBMR(profile: UserProfile, bodyFatPct: Double?, completeness: UserProfileCompleteness.Status) -> Double? {
        guard completeness.complete else { return nil }
        if let bf = bodyFatPct, bf > 0, bf < 60 {
            return max(800, katchMcArdleBMR(weightKg: profile.weightKg, bodyFatPct: bf))
        }
        return max(800, mifflinStJeorBMR(weightKg: profile.weightKg, heightCm: profile.heightCm,
                                         age: profile.age, sex: profile.sex))
    }

    static func met(for sport: ActivitySport) -> Double {
        switch sport {
        case .walk: return metWalk
        case .run: return metRun
        case .cycle: return metCycle
        case .other: return metOther
        }
    }

    public static func estimateBout(hr: [HRSample], profile: UserProfile,
                                    hrmax: Double, restingHR: Double,
                                    sport: ActivitySport, durationS: Double,
                                    completeness: UserProfileCompleteness.Status,
                                    bodyFatPct: Double?) -> BoutEnergy {
        let seg = hr.filter { $0.bpm > 0 }
        if completeness.complete, !seg.isEmpty {
            let (kcal, _) = Calories.estimateBoutCalories(seg, profile: profile,
                                                          hrmax: hrmax, restingHR: restingHR)
            return BoutEnergy(kcal: kcal, quality: 0.75, method: .keytel)
        }
        guard let bmr = dailyBMR(profile: profile, bodyFatPct: bodyFatPct, completeness: completeness),
              durationS > 0 else {
            return BoutEnergy(kcal: nil, quality: 0, method: .withheld)
        }
        let hours = durationS / 3600.0
        let kcal = bmr / 24.0 * met(for: sport) * hours
        return BoutEnergy(kcal: kcal, quality: 0.35, method: .metFallback)
    }

    /// Whole-day active kcal from HR (Keytel path) plus resting BMR for 24h when profile complete.
    public static func estimateDay(hr: [HRSample], profile: UserProfile,
                                   hrmax: Double, restingHR: Double?,
                                   completeness: UserProfileCompleteness.Status,
                                   bodyFatPct: Double?,
                                   boutWindows: [(start: Int, end: Int)]) -> DayEnergy {
        guard completeness.complete else {
            return DayEnergy(activeKcal: nil, bmrKcal: nil, totalKcal: nil, quality: 0, method: .withheld)
        }
        let bmrDay = dailyBMR(profile: profile, bodyFatPct: bodyFatPct, completeness: completeness)!
        guard !hr.isEmpty else {
            return DayEnergy(activeKcal: nil, bmrKcal: bmrDay, totalKcal: bmrDay, quality: 0.2, method: .withheld)
        }
        let active = Calories.estimateDayCalories(hr, profile: profile, hrmax: hrmax,
                                                  restingHR: restingHR)
        _ = boutWindows
        let quality = hr.isEmpty ? 0.3 : 0.7
        let total = active + bmrDay
        return DayEnergy(activeKcal: active, bmrKcal: bmrDay, totalKcal: total,
                         quality: quality, method: .keytel)
    }
}
