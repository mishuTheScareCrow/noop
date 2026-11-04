import Foundation

/// Centralized non-clinical strings for baseline-deviation health flags. Never names conditions (no AFib, apnea, etc.).
public enum HealthFlagCopy {

    public static let informationalFooter =
        "Informational only — not a diagnosis."

    public enum Key: String, Equatable, Sendable {
        case anomalyHeadsUp
        case anomalySuppressed
        case cycleShift
        case irregularPulse
        case breathingPattern
        case daytimeStress
        case withheldLowQuality
    }

    public static func text(for key: Key, args: [String: String] = [:]) -> String {
        switch key {
        case .anomalyHeadsUp:
            let detail = args["detail"] ?? "Several resting signals shifted together"
            return "\(detail) — consider taking it easy. On-device estimate (approximate). \(informationalFooter)"
        case .anomalySuppressed:
            return "Signals shifted, but journal tags may explain it. \(informationalFooter)"
        case .cycleShift:
            return "Temperature pattern suggestive of a post-ovulatory shift — awareness only, not contraception. \(informationalFooter)"
        case .irregularPulse:
            return "Irregular pulse pattern detected — consider talking to a clinician. \(informationalFooter)"
        case .breathingPattern:
            return "We noticed an unusual breathing pattern during sleep — informational only; consider discussing with a clinician if this persists. \(informationalFooter)"
        case .daytimeStress:
            return "Elevated autonomic load pattern during still periods today — see Stress for detail. \(informationalFooter)"
        case .withheldLowQuality:
            return "Not enough reliable sensor data for this flag today. \(informationalFooter)"
        }
    }
}
