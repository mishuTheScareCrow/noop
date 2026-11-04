import Foundation
import WhoopProtocol

/// Profile completeness for shadow energy estimation (Keytel requires explicit body metrics).
public enum UserProfileCompleteness {

    public static let bodyMetricsSavedKey = "profile.bodyMetricsSaved"

    public struct Status: Equatable, Sendable {
        public let complete: Bool
        public let missing: [String]
        public init(complete: Bool, missing: [String]) {
            self.complete = complete; self.missing = missing
        }
    }

    public static func status(profile: UserProfile, bodyMetricsSaved: Bool) -> Status {
        var missing: [String] = []
        if !bodyMetricsSaved { missing.append("bodyMetricsSaved") }
        if profile.age <= 0 { missing.append("age") }
        if profile.weightKg <= 0 { missing.append("weightKg") }
        if profile.heightCm <= 0 { missing.append("heightCm") }
        let sx = profile.sex.lowercased()
        if sx != "male" && sx != "female" && sx != "nonbinary" { missing.append("sex") }
        return Status(complete: missing.isEmpty, missing: missing)
    }
}
