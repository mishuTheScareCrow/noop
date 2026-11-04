import Foundation

public enum ActivityShadowExporter {

    public static func json(day: String, result: ActivityDayResult) -> String {
        struct Payload: Codable {
            let algoVersion: Int
            let day: String
            let steps: Int?
            let stepsSource: String
            let stepsQuality: Double
            let cadenceSpm: Double?
            let energyMethod: String
            let energyQuality: Double
            let vo2max: Double?
            let vo2Source: String
            let fitnessAge: Double?
            let workoutCount: Int
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(Payload(
            algoVersion: result.algoVersion, day: day,
            steps: result.steps, stepsSource: result.stepsSource, stepsQuality: result.stepsQuality,
            cadenceSpm: result.cadenceSpm, energyMethod: result.energyMethod,
            energyQuality: result.energyQuality, vo2max: result.vo2maxShadow,
            vo2Source: result.vo2maxSource, fitnessAge: result.fitnessAgeShadow,
            workoutCount: result.workouts.count)),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    public static func workoutsJSON(_ workouts: [DetectedActivityBout]) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(workouts),
              let s = String(data: data, encoding: .utf8) else { return "[]" }
        return s
    }

    public static func appendJSONLine(to url: URL, day: String, result: ActivityDayResult) throws {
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

public enum ActivityShadow {

    public static func run(input: ActivityComputer.Input) -> ActivityShadowComparison {
        guard let result = ActivityComputer.compute(input) else {
            return ActivityShadowComparison(day: input.day,
                                            lines: ["[activity] day=\(input.day) insufficient data"],
                                            result: nil, exportJSON: "{}")
        }
        var lines = [
            "[activity] day=\(result.day) steps=\(result.steps.map(String.init) ?? "nil") " +
                "src=\(result.stepsSource) q=\(String(format: "%.2f", result.stepsQuality))",
            "[activity] energy method=\(result.energyMethod) active=\(result.activeKcalShadow.map { String(format: "%.0f", $0) } ?? "nil") " +
                "q=\(String(format: "%.2f", result.energyQuality))",
            "[activity] vo2=\(result.vo2maxShadow.map { String(format: "%.1f", $0) } ?? "nil") " +
                "src=\(result.vo2maxSource) fa=\(result.fitnessAgeShadow.map { String(format: "%.0f", $0) } ?? "nil")",
            "[activity] bouts=\(result.workouts.count)",
        ]
        let export = ActivityShadowExporter.json(day: input.day, result: result)
        return ActivityShadowComparison(day: input.day, lines: lines, result: result, exportJSON: export)
    }
}
