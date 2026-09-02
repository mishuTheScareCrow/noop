import Foundation

/// Optional WHOOP-familiar labels for Charge / Effort / Rest.
enum ScoreNames {
    static let familiarKey = "scoreNames.whoopFamiliar"

    static var familiar: Bool { UserDefaults.standard.bool(forKey: familiarKey) }

    static func charge(_ familiar: Bool = familiar) -> String { familiar ? "Recovery" : "Charge" }
    static func effort(_ familiar: Bool = familiar) -> String { familiar ? "Strain" : "Effort" }
    static func rest(_ familiar: Bool = familiar) -> String { familiar ? "Sleep" : "Rest" }
}
