import Foundation
import WhoopProtocol

public enum TrainingLoadShadowExporter {

    public static func json(day: String, result: TrainingLoadDayResult) -> String {
        struct Payload: Codable {
            let algoVersion: Int
            let day: String
            let breakdown: EffortLoadBreakdown
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(Payload(algoVersion: result.algoVersion, day: day,
                                                   breakdown: result.breakdown)),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    public static func appendJSONLine(to url: URL, day: String, result: TrainingLoadDayResult) throws {
        let line = json(day: day, result: result) + "\n"
        if FileManager.default.fileExists(atPath: url.path) {
            let h = try FileHandle(forWritingTo: url)
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: Data(line.utf8))
        } else {
            try line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

public enum TrainingLoadShadow {

    public static func run(day: String,
                           hr: [HRSample],
                           gravity: [GravitySample],
                           profile: UserProfile,
                           restingHR: Double,
                           hrMaxOverride: Int,
                           hrMaxState: AdaptiveHRMaxState,
                           loadState: BanisterFitnessFatigue.LoadState,
                           trimpMethod: TrimpMethodPreference,
                           muscularLoadEnabled: Bool,
                           liveStrain100: Double?,
                           workouts: [ExerciseSession]) -> TrainingLoadShadowComparison {
        let input = TrainingLoadComputer.Input(
            day: day, hr: hr, gravity: gravity, profile: profile,
            restingHR: restingHR, hrMaxOverride: hrMaxOverride,
            hrMaxState: hrMaxState, trimpMethod: trimpMethod,
            muscularLoadEnabled: muscularLoadEnabled,
            loadState: loadState, liveStrain100: liveStrain100, workouts: workouts)
        guard let result = TrainingLoadComputer.compute(input) else {
            let lines = ["[training-load] day=\(day) insufficient HR / invalid HRR"]
            return TrainingLoadShadowComparison(day: day, lines: lines, result: nil, exportJSON: "{}")
        }
        var lines = [
            "[training-load] day=\(day) shadowStrain21=\(String(format: "%.1f", result.strain21)) " +
                "trimp=\(String(format: "%.0f", result.trimp)) hrmax=\(Int(result.hrMaxUsed)) (\(result.hrMaxSource))",
        ]
        if let live = liveStrain100 {
            lines.append("[training-load] liveStrain100=\(String(format: "%.1f", live)) " +
                          "delta=\(String(format: "%+.1f", result.strain100 - live))")
        }
        if let acwr = result.acwrEwma {
            lines.append("[training-load] CTL=\(String(format: "%.0f", result.ctl ?? 0)) " +
                         "ATL=\(String(format: "%.0f", result.atl ?? 0)) TSB=\(String(format: "%+.0f", result.tsb ?? 0)) " +
                         "ACWR=\(String(format: "%.2f", acwr))")
        }
        let export = TrainingLoadShadowExporter.json(day: day, result: result)
        return TrainingLoadShadowComparison(day: day, lines: lines, result: result, exportJSON: export)
    }
}
