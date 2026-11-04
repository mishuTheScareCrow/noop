import Foundation
import WhoopStore

/// Rows for `computed_metrics.csv` (user-initiated export). Respects cycle privacy opt-in.
public enum ComputedMetricsExport {
    public static let ALGO_VERSION = "computed-metrics-csv-v1"

    public struct Row: Equatable, Sendable {
        public let day: String
        public let metricKey: String
        public let value: Double
        public let quality: Double
        public let source: String
        public let algoVersion: String
        public let unit: String?

        public init(day: String, metricKey: String, value: Double, quality: Double,
                    source: String, algoVersion: String, unit: String? = nil) {
            self.day = day
            self.metricKey = metricKey
            self.value = value
            self.quality = quality
            self.source = source
            self.algoVersion = algoVersion
            self.unit = unit
        }
    }

    /// Build export rows from merged daily metrics + optional metric series sidecar.
    public static func rows(computedDays: [DailyMetric],
                            computedDeviceId: String,
                            seriesByKey: [String: [MetricPoint]],
                            includeCyclePrivate: Bool) -> [Row] {
        var out: [Row] = []
        let src = "noop (APPROXIMATE)"
        for d in computedDays {
            append(&out, day: d.day, key: "recovery", d.recovery, unit: "%", source: src)
            append(&out, day: d.day, key: "strain", d.strain, unit: nil, source: src)
            append(&out, day: d.day, key: "avg_hrv", d.avgHrv, unit: "ms", source: src)
            append(&out, day: d.day, key: "resting_hr", d.restingHr.map(Double.init), unit: "bpm", source: src)
            if includeCyclePrivate {
                append(&out, day: d.day, key: "cycle_private_opt_in", 1, unit: nil, source: src)
            }
        }
        for (key, points) in seriesByKey {
            for p in points {
                out.append(Row(day: p.day, metricKey: "series:\(key)", value: p.value,
                                 quality: 1, source: src, algoVersion: ALGO_VERSION, unit: nil))
            }
        }
        return out.sorted { $0.day < $1.day || ($0.day == $1.day && $0.metricKey < $1.metricKey) }
    }

    public static func csv(_ rows: [Row]) -> String {
        var lines = ["day,metric_key,value,quality,source,algo_version,unit"]
        for r in rows {
            let unit = r.unit.map { csvField($0) } ?? ""
            lines.append("\(r.day),\(csvField(r.metricKey)),\(num(r.value)),\(num(r.quality)),\(csvField(r.source)),\(csvField(r.algoVersion)),\(unit)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func append(_ out: inout [Row], day: String, key: String, _ v: Double?,
                               unit: String?, source: String) {
        guard let v, v.isFinite else { return }
        out.append(Row(day: day, metricKey: key, value: v, quality: 1, source: source,
                       algoVersion: ALGO_VERSION, unit: unit))
    }

    private static func num(_ v: Double) -> String {
        v == v.rounded() && abs(v) < 1e15 ? String(format: "%.0f", v) : String(format: "%.4f", v)
    }

    private static func csvField(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") { return "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        return s
    }
}
