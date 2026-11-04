import Foundation

/// JSON export for WHOOP CSV validation (`tools/sleep/validate_sleep_wake.py`).
public enum SleepWakeShadowExporter {

    public struct ExportRow: Equatable, Codable {
        public let day: String
        public let start: Int
        public let end: Int
        public let isMain: Bool
        public let isNap: Bool
        public let tibMin: Double
        public let tstMin: Double
        public let solMin: Double
        public let wasoMin: Double
        public let efficiency: Double
    }

    public static func json(day: String, sessions: [SleepWakeSession]) -> String {
        let rows = sessions.map {
            ExportRow(day: day, start: $0.start, end: $0.end,
                      isMain: $0.isMain, isNap: $0.isNap,
                      tibMin: $0.metrics.tibMin, tstMin: $0.metrics.tstMin,
                      solMin: $0.metrics.solMin, wasoMin: $0.metrics.wasoMin,
                      efficiency: $0.metrics.efficiency)
        }
        struct Payload: Codable {
            let algoVersion: Int
            let sessions: [ExportRow]
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(Payload(algoVersion: SleepWakeActigraphyAlgo.ALGO_VERSION, sessions: rows)),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    /// Append one day's export line to a JSONL file (creates file if needed).
    public static func appendJSONLine(to url: URL, day: String, sessions: [SleepWakeSession]) throws {
        let line = json(day: day, sessions: sessions)
        let out = line + "\n"
        if FileManager.default.fileExists(atPath: url.path) {
            let h = try FileHandle(forWritingTo: url)
            defer { try? h.close() }
            try h.seekToEnd()
            try h.write(contentsOf: Data(out.utf8))
        } else {
            try out.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
