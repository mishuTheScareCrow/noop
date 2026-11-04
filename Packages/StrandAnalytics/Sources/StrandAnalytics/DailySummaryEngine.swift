import Foundation

// DailySummaryEngine — one cautious paragraph summarizing today's scores for TTS.
//
// Informational only; not diagnostic. Pure, DB-free.

public enum DailySummaryEngine {
    public static let ALGO_VERSION = "daily-summary-v1"

    public struct Input: Equatable, Sendable {
        public var charge: Double?
        public var effort: Double?
        public var restScore: Double?
        public var sleepHours: Double?
        public var topJournalFlag: String?
        public var healthFlagLabel: String?

        public init(charge: Double? = nil, effort: Double? = nil, restScore: Double? = nil,
                    sleepHours: Double? = nil, topJournalFlag: String? = nil,
                    healthFlagLabel: String? = nil) {
            self.charge = charge
            self.effort = effort
            self.restScore = restScore
            self.sleepHours = sleepHours
            self.topJournalFlag = topJournalFlag
            self.healthFlagLabel = healthFlagLabel
        }
    }

    public struct Output: Equatable, Sendable {
        public let paragraph: String
        public let quality: Double
        public let algoVersion: String
    }

    public static func summarize(_ input: Input) -> Output {
        var parts: [String] = []
        var signals = 0
        if let c = input.charge {
            parts.append("Charge is about \(Int(c.rounded())) percent.")
            signals += 1
        }
        if let e = input.effort {
            parts.append("Effort is around \(Int(e.rounded())).")
            signals += 1
        }
        if let r = input.restScore {
            parts.append("Rest scored \(Int(r.rounded())) percent.")
            signals += 1
        }
        if let h = input.sleepHours {
            parts.append(String(format: "You logged about %.1f hours of sleep.", h))
            signals += 1
        }
        if let j = input.topJournalFlag, !j.isEmpty {
            parts.append("Journal note: \(j).")
            signals += 1
        }
        if let f = input.healthFlagLabel, !f.isEmpty {
            parts.append("Health pattern flag for awareness: \(f). This is informational, not a diagnosis.")
            signals += 1
        }
        let q = min(1.0, Double(signals) / 3.0)
        if parts.isEmpty {
            return Output(paragraph: "Not enough data logged yet for a daily summary. Sync or log sleep to hear more.",
                          quality: 0, algoVersion: ALGO_VERSION)
        }
        return Output(paragraph: parts.joined(separator: " "), quality: q, algoVersion: ALGO_VERSION)
    }
}
