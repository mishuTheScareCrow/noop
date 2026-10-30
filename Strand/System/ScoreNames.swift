import Foundation

/// Optional WHOOP-familiar labels for Charge / Effort / Rest.
/// Default ON when the key is unset (same pattern as `MacDashboardMode`).
enum ScoreNames {
    static let familiarKey = "scoreNames.whoopFamiliar"

    static var familiar: Bool {
        if UserDefaults.standard.object(forKey: familiarKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: familiarKey)
    }

    static func setFamiliar(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: familiarKey)
    }

    static func charge(_ familiar: Bool = familiar) -> String { familiar ? "Recovery" : "Charge" }
    static func effort(_ familiar: Bool = familiar) -> String { familiar ? "Strain" : "Effort" }
    static func rest(_ familiar: Bool = familiar) -> String { familiar ? "Sleep" : "Rest" }
}
