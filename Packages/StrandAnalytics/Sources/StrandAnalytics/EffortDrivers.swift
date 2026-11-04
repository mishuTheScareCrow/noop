import Foundation

/// Ordered Effort / training-load explainability rows (mirror ChargeDrivers honesty rules).
public struct EffortDriver: Equatable, Sendable {
    public let label: String
    public let valueText: String
    public let detail: String

    public init(label: String, valueText: String, detail: String) {
        self.label = label; self.valueText = valueText; self.detail = detail
    }
}

public enum EffortDrivers {

    /// Build UI rows from a shadow breakdown; omit rows when data is missing.
    public static func fromBreakdown(_ b: EffortLoadBreakdown) -> [EffortDriver] {
        var rows: [EffortDriver] = []
        rows.append(EffortDriver(
            label: "Cardiovascular load",
            valueText: String(format: "%.1f / 21", b.strain21),
            detail: "TRIMP \(Int(b.trimp.rounded())) via \(b.trimpMethod) · HRmax \(Int(b.hrMaxUsed)) bpm (\(b.hrMaxSource))"))

        let z45 = (b.zoneMinutes.count > 4 ? b.zoneMinutes[4] + b.zoneMinutes[5] : 0)
        if z45 > 0.5 {
            rows.append(EffortDriver(
                label: "Time in zones 4–5",
                valueText: String(format: "%.0f min", z45),
                detail: "Higher heart-rate reserve minutes drive most of today's load."))
        }

        if let top = b.workouts.max(by: { $0.trimpShare < $1.trimpShare }), top.trimpShare > 0.05 {
            let durMin = max(1, (top.end - top.start) / 60)
            rows.append(EffortDriver(
                label: "Top workout",
                valueText: String(format: "%d min · %.0f%% of load", durMin, top.trimpShare * 100),
                detail: String(format: "Avg HR %.0f bpm, peak %d bpm.", top.avgHr, top.peakHr)))
        }

        if let tsb = b.tsb {
            rows.append(EffortDriver(
                label: "Training balance (TSB)",
                valueText: String(format: "%+.0f", tsb),
                detail: "Chronic minus acute load (Banister EWMA). Informational trend only."))
        }

        if let acwr = b.acwrEwma {
            rows.append(EffortDriver(
                label: "Acute:chronic load (EWMA)",
                valueText: String(format: "%.2f", acwr),
                detail: "Distinct from the simple 7d/28d strain ratio on the readiness card."))
        }

        if let h1 = b.hrr1Median {
            rows.append(EffortDriver(
                label: "Heart-rate recovery",
                valueText: String(format: "−%.0f bpm at 1 min", h1),
                detail: b.hrr2Median.map { String(format: "−%.0f bpm at 2 min median across workouts.", $0) }
                    ?? "Median 1-minute drop after workouts (approximate)."))
        }

        if let m = b.muscularLoadExperimental, let q = b.muscularLoadQuality, q > 0.2 {
            rows.append(EffortDriver(
                label: "Muscular load (experimental)",
                valueText: String(format: "%.0f", m),
                detail: "Gravity-motion proxy — not true accelerometer load."))
        }

        if let live = b.liveStrain100, let d = b.deltaVsLive {
            rows.append(EffortDriver(
                label: "Vs live Effort",
                valueText: String(format: "%+.1f pts", d),
                detail: String(format: "Shadow %.1f vs live %.1f on 0–100 axis.", b.strain100, live)))
        }
        return rows
    }
}
