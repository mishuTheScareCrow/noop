import SwiftUI
import StrandDesign

/// Sleep Coach product surface on top of existing need / debt math.
struct SleepCoachCard: View {
    let sleptMin: Double?
    let needMin: Double
    let debtMin: Double?
    let consistency: String

    /// WHOOP-style sleep performance goal: Peak (100%), Perform (85%), Get By (70%).
    enum SleepGoal: String, CaseIterable, Identifiable {
        case peak = "Peak"
        case perform = "Perform"
        case getBy = "Get By"
        var id: String { rawValue }
        var factor: Double {
            switch self {
            case .peak: return 1.0
            case .perform: return 0.85
            case .getBy: return 0.70
            }
        }
        var pctLabel: String { "\(Int(factor * 100))%" }
    }

    @AppStorage("noop.sleepCoachGoal") private var goalRaw = SleepGoal.peak.rawValue
    private var goal: SleepGoal { SleepGoal(rawValue: goalRaw) ?? .peak }

    private var adjustedNeedMin: Double { needMin * goal.factor }

    var body: some View {
        let familiar = ScoreNames.familiar
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Sleep Coach", overline: familiar ? "Sleep" : "Rest",
                          trailing: String(localized: "need · debt · consistency"))
            NoopCard(tint: StrandPalette.restColor) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    // Goal selector matching WHOOP's Sleep Coach (Peak / Perform / Get By)
                    HStack(spacing: 6) {
                        ForEach(SleepGoal.allCases) { g in
                            let selected = g == goal
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) { goalRaw = g.rawValue }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(g.rawValue)
                                    Text(g.pctLabel)
                                        .opacity(0.75)
                                }
                                .font(StrandFont.caption.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? StrandPalette.textPrimary : StrandPalette.textTertiary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule().fill(selected ? StrandPalette.restColor.opacity(0.24) : StrandPalette.surfaceInset)
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? StrandPalette.restColor.opacity(0.5) : Color.clear, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack {
                        coachStat("Target", duration(adjustedNeedMin))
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
        let delta = slept - adjustedNeedMin
        if delta >= 20 { return "You banked extra rest for your \(goal.rawValue) goal. A later bedtime is fine if tomorrow is light." }
        if delta <= -20 { return "You’re short of your \(goal.rawValue) target. An earlier lights-out tonight is the highest-leverage move." }
        return "On target for your \(goal.rawValue) sleep need. Keep the same wind-down window."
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

/// Optimal strain / in-day coaching from stored Effort + Recovery + live HR (WHOOP Strain Coach style).
struct StrainCoachCard: View {
    let effort: Double?
    let recovery: Double?
    let liveBpm: Int?

    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = EffortScale.whoop.rawValue
    private var effortScale: EffortScale { UnitPrefs.resolveEffortScale(effortScaleRaw) }

    var body: some View {
        let familiar = ScoreNames.familiar
        let spentStored = effort ?? 0
        let current = UnitFormatter.effortValue(spentStored, scale: effortScale)
        let maxScale = effortScale == .whoop ? 21.0 : 100.0
        let target = optimalRange(recovery: recovery, maxScale: maxScale)
        let status = strainStatus(current: current, low: target.low, high: target.high)

        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Strain Coach", overline: familiar ? "Strain" : "Effort",
                          trailing: status.label)
            NoopCard(tint: status.tint) {
                VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                    HStack {
                        coachStat(ScoreNames.effort(familiar),
                                  effort != nil ? UnitFormatter.effortDisplay(spentStored, scale: effortScale) : "—")
                        coachStat("Optimal",
                                  effortScale == .whoop
                                    ? String(format: "%.1f–%.1f", target.low, target.high)
                                    : String(format: "%.0f–%.0f", target.low, target.high))
                        coachStat("Live HR", liveBpm.map { "\($0) bpm" } ?? "—")
                    }
                    // Optimal strain range bar
                    GeometryReader { geo in
                        let w = max(1, geo.size.width)
                        let lowX = CGFloat(min(1, max(0, target.low / maxScale))) * w
                        let highX = CGFloat(min(1, max(0, target.high / maxScale))) * w
                        let curX = CGFloat(min(1, max(0, current / maxScale))) * w
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(StrandPalette.surfaceInset)
                                .frame(height: 8)
                            Capsule()
                                .fill(StrandPalette.chargeColor.opacity(0.35))
                                .frame(width: max(8, highX - lowX), height: 8)
                                .offset(x: lowX)
                            Capsule()
                                .fill(status.tint)
                                .frame(width: max(4, curX), height: 8)
                        }
                    }
                    .frame(height: 8)
                    Text(read(current: current, target: target, recovery: recovery))
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func optimalRange(recovery: Double?, maxScale: Double) -> (low: Double, high: Double) {
        let rec = recovery ?? 50.0
        let low21: Double
        let high21: Double
        if rec >= 67 {
            low21 = 14.0; high21 = 18.0
        } else if rec >= 34 {
            low21 = 10.0; high21 = 14.0
        } else {
            low21 = 6.0; high21 = 10.0
        }
        let scaleFactor = maxScale / 21.0
        return (low21 * scaleFactor, high21 * scaleFactor)
    }

    private func strainStatus(current: Double, low: Double, high: Double) -> (label: String, tint: Color) {
        if current < low { return ("Below target", StrandPalette.effortColor) }
        if current <= high { return ("Optimal zone", StrandPalette.chargeColor) }
        return ("Overreaching", StrandPalette.statusWarning)
    }

    private func read(current: Double, target: (low: Double, high: Double), recovery: Double?) -> String {
        if current < target.low {
            if (recovery ?? 50) >= 67 {
                return "Green \(ScoreNames.charge()) — plenty of room to push into your optimal zone."
            }
            return "Room to build moderate aerobic load toward your optimal range."
        }
        if current <= target.high {
            return "Right in your optimal \(ScoreNames.effort().lowercased()) zone for today’s \(ScoreNames.charge().lowercased())."
        }
        if (recovery ?? 50) < 34 {
            return "High load on a low \(ScoreNames.charge().lowercased()) day — prioritize recovery and wind down early."
        }
        return "Above your optimal range — great push; focus on hydration and sleep tonight."
    }

    private func coachStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            Text(value).font(StrandFont.number(18)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
