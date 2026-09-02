import SwiftUI
import StrandDesign

/// Sleep Coach product surface on top of existing need / debt math.
struct SleepCoachCard: View {
    let sleptMin: Double?
    let needMin: Double
    let debtMin: Double?
    let consistency: String

    var body: some View {
        let familiar = ScoreNames.familiar
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Sleep Coach", overline: familiar ? "Sleep" : "Rest",
                          trailing: String(localized: "need · debt · consistency"))
            NoopCard(tint: StrandPalette.restColor) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    HStack {
                        coachStat("Need", duration(needMin))
                        coachStat("Last night", sleptMin.map(duration) ?? "—")
                        coachStat("Debt", debtMin.map(signedDuration) ?? "—")
                    }
                    Text(read)
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(consistency)
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
        }
    }

    private var read: String {
        guard let slept = sleptMin else {
            return "Wear the strap overnight. Sleep Coach fills in after a few scored nights — scores need N nights, same as WHOOP."
        }
        let delta = slept - needMin
        if delta >= 20 { return "You banked extra rest. A later bedtime is fine if tomorrow is light." }
        if delta <= -20 { return "You’re short of your need. An earlier lights-out tonight is the highest-leverage move." }
        return "On target for your personal need. Keep the same wind-down window."
    }

    private func coachStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            Text(value).font(StrandFont.number(18)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func duration(_ min: Double) -> String {
        let h = Int(min) / 60
        let m = Int(min) % 60
        return "\(h)h \(m)m"
    }
    private func signedDuration(_ min: Double) -> String {
        (min >= 0 ? "+" : "−") + duration(abs(min))
    }
}

/// Remaining strain / in-day coaching from stored Effort + live HR.
struct StrainCoachCard: View {
    let effort: Double?
    let recovery: Double?
    let liveBpm: Int?

    var body: some View {
        let familiar = ScoreNames.familiar
        let spent = effort ?? 0
        let leftover = max(0, 21 - (spent / 100 * 21))
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Strain Coach", overline: familiar ? "Strain" : "Effort",
                          trailing: String(localized: "remaining today"))
            NoopCard(tint: StrandPalette.chargeColor) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    HStack {
                        coachStat(ScoreNames.effort(familiar), String(format: "%.0f", spent))
                        coachStat("Left (0–21)", String(format: "%.1f", leftover))
                        coachStat("Live HR", liveBpm.map { "\($0)" } ?? "—")
                    }
                    Text(read(spent: spent, recovery: recovery))
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func read(spent: Double, recovery: Double?) -> String {
        if spent < 8 { return "Plenty of room. A quality session still fits." }
        if spent < 14 { return "Useful load in the bank. Keep the next block aerobic unless recovery is green." }
        if (recovery ?? 50) < 34 { return "High load on a low \(ScoreNames.charge()) day — cap intensity." }
        return "You’re in the red zone of the day. Technical work over grind."
    }

    private func coachStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            Text(value).font(StrandFont.number(18)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
