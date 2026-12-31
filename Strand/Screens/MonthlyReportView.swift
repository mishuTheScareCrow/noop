import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// MARK: - [ADD-06] Monthly Performance Assessment (On-Device)

/// In-app interactive Monthly Performance Assessment with month-over-month deltas for
/// Sleep consistency, Strain balance & Recovery, HRV & Resting HR trends, and top
/// positive/negative Journal habits. Keeps the existing PDF `TrendsReportSheet` intact.
struct MonthlyReportView: View {
    @EnvironmentObject var repo: Repository

    /// 0 = current month, 1 = last month, etc.
    @State private var monthOffset: Int = 0
    @State private var showPdfExport = false
    @State private var topPositiveHabits: [HabitSummary] = []
    @State private var topNegativeHabits: [HabitSummary] = []

    struct HabitSummary: Identifiable {
        let id: String
        let name: String
        let deltaText: String
        let detail: String
    }

    private var selectedMonthDate: Date {
        Calendar.current.date(byAdding: .month, value: -monthOffset, to: Date()) ?? Date()
    }

    private var previousMonthDate: Date {
        Calendar.current.date(byAdding: .month, value: -(monthOffset + 1), to: Date()) ?? Date()
    }

    private var selectedPrefix: String { Self.monthPrefixFmt.string(from: selectedMonthDate) }
    private var previousPrefix: String { Self.monthPrefixFmt.string(from: previousMonthDate) }

    private var currentDays: [DailyMetric] {
        repo.days.filter { $0.day.hasPrefix(selectedPrefix) }
    }

    private var prevDays: [DailyMetric] {
        repo.days.filter { $0.day.hasPrefix(previousPrefix) }
    }

    var body: some View {
        ScreenScaffold(title: "Monthly Report",
                       subtitle: "On-device performance assessment with month-over-month deltas.",
                       topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                monthStepper
                if currentDays.isEmpty {
                    NoopCard {
                        Text("No recorded days in \(Self.monthTitleFmt.string(from: selectedMonthDate)) yet.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                    }
                } else {
                    sleepCard
                    recoveryAndStrainCard
                    hrvAndRhrCard
                    habitsCard
                    pdfExportCard
                }
            }
        }
        .task(id: "\(monthOffset)-\(repo.refreshSeq)") {
            await computeHabits()
        }
        .sheet(isPresented: $showPdfExport) {
            TrendsReportSheet(days: repo.days)
        }
    }

    private var monthStepper: some View {
        NoopCard {
            HStack {
                Button { monthOffset += 1 } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(StrandPalette.textPrimary)
                        .padding(8)
                }
                .buttonStyle(.plain)

                Spacer()
                Text(Self.monthTitleFmt.string(from: selectedMonthDate).uppercased())
                    .font(StrandFont.overline)
                    .tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textPrimary)
                Spacer()

                Button {
                    if monthOffset > 0 { monthOffset -= 1 }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(monthOffset > 0 ? StrandPalette.textPrimary : StrandPalette.textTertiary.opacity(0.4))
                        .padding(8)
                }
                .buttonStyle(.plain)
                .disabled(monthOffset == 0)
            }
        }
    }

    // MARK: - 1. Sleep Consistency & Score

    private var sleepCard: some View {
        let curSleepMin = mean(currentDays.compactMap { $0.totalSleepMin }.filter { $0 > 0 })
        let prevSleepMin = mean(prevDays.compactMap { $0.totalSleepMin }.filter { $0 > 0 })
        let curEff = mean(currentDays.compactMap(\.efficiency))
        let prevEff = mean(prevDays.compactMap(\.efficiency))
        let consistency = sleepConsistencyPct(currentDays)
        let prevConsistency = sleepConsistencyPct(prevDays)

        return NoopCard(tint: StrandPalette.restColor) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Sleep Consistency", overline: "Rest")
                HStack(spacing: 16) {
                    metricBlock(
                        title: "Avg Duration",
                        value: curSleepMin.map { String(format: "%.1fh", $0 / 60) } ?? "—",
                        delta: deltaString(cur: curSleepMin.map { $0 / 60 }, prev: prevSleepMin.map { $0 / 60 }, unit: "h", decimals: 1, higherIsBetter: true),
                        color: StrandPalette.restColor
                    )
                    metricBlock(
                        title: "Avg Efficiency",
                        value: curEff.map { "\(Int($0.rounded()))%" } ?? "—",
                        delta: deltaString(cur: curEff, prev: prevEff, unit: "%", decimals: 0, higherIsBetter: true),
                        color: StrandPalette.restColor
                    )
                    metricBlock(
                        title: "Consistency",
                        value: consistency.map { "\(Int($0.rounded()))%" } ?? "—",
                        delta: deltaString(cur: consistency, prev: prevConsistency, unit: "%", decimals: 0, higherIsBetter: true),
                        color: StrandPalette.restColor
                    )
                }
            }
        }
    }

    // MARK: - 2. Strain Balance & Recovery

    private var recoveryAndStrainCard: some View {
        let curRec = mean(currentDays.compactMap(\.recovery))
        let prevRec = mean(prevDays.compactMap(\.recovery))
        let curStrain = mean(currentDays.compactMap(\.strain))
        let prevStrain = mean(prevDays.compactMap(\.strain))

        let greenDays = currentDays.compactMap(\.recovery).filter { $0 >= 67 }.count
        let yellowDays = currentDays.compactMap(\.recovery).filter { $0 >= 34 && $0 < 67 }.count
        let redDays = currentDays.compactMap(\.recovery).filter { $0 < 34 }.count

        return NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Recovery & Strain Balance", overline: "Performance")
                HStack(spacing: 16) {
                    metricBlock(
                        title: "Avg Recovery",
                        value: curRec.map { "\(Int($0.rounded()))%" } ?? "—",
                        delta: deltaString(cur: curRec, prev: prevRec, unit: "%", decimals: 0, higherIsBetter: true),
                        color: curRec.map { StrandPalette.recoveryColor($0) } ?? StrandPalette.chargeColor
                    )
                    metricBlock(
                        title: "Avg Strain",
                        value: curStrain.map { String(format: "%.1f", $0 * 0.21) } ?? "—",
                        delta: deltaString(cur: curStrain.map { $0 * 0.21 }, prev: prevStrain.map { $0 * 0.21 }, unit: "", decimals: 1, higherIsBetter: true),
                        color: StrandPalette.effortColor
                    )
                }
                HStack(spacing: 10) {
                    zonePill("\(greenDays) Green", color: StrandPalette.recovery100)
                    zonePill("\(yellowDays) Yellow", color: StrandPalette.recovery055)
                    zonePill("\(redDays) Red", color: StrandPalette.recovery000)
                }
            }
        }
    }

    // MARK: - 3. HRV & Resting HR Trend

    private var hrvAndRhrCard: some View {
        let curHrv = mean(currentDays.compactMap(\.avgHrv))
        let prevHrv = mean(prevDays.compactMap(\.avgHrv))
        let curRhr = mean(currentDays.compactMap { $0.restingHr.map(Double.init) })
        let prevRhr = mean(prevDays.compactMap { $0.restingHr.map(Double.init) })
        let hrvSeries = currentDays.compactMap(\.avgHrv)

        return NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("HRV & Resting HR Trend", overline: "Autonomic")
                HStack(spacing: 16) {
                    metricBlock(
                        title: "Avg HRV",
                        value: curHrv.map { "\(Int($0.rounded())) ms" } ?? "—",
                        delta: deltaString(cur: curHrv, prev: prevHrv, unit: " ms", decimals: 0, higherIsBetter: true),
                        color: StrandPalette.statusPositive
                    )
                    metricBlock(
                        title: "Resting HR",
                        value: curRhr.map { "\(Int($0.rounded())) bpm" } ?? "—",
                        delta: deltaString(cur: curRhr, prev: prevRhr, unit: " bpm", decimals: 0, higherIsBetter: false),
                        color: StrandPalette.accent
                    )
                }
                if hrvSeries.count >= 2 {
                    Sparkline(values: hrvSeries, gradient: StrandPalette.recoveryGradient)
                        .frame(height: 64)
                }
            }
        }
    }

    // MARK: - 4. Top Positive & Negative Habits

    private var habitsCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("Top Journal Habits", overline: "Impact")
                if topPositiveHabits.isEmpty && topNegativeHabits.isEmpty {
                    Text("Log habits in your morning Journal to see your top monthly drivers.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                } else {
                    if !topPositiveHabits.isEmpty {
                        Text("HELPERS")
                            .font(StrandFont.overlineScaled(9))
                            .foregroundStyle(StrandPalette.statusPositive)
                        ForEach(topPositiveHabits) { h in habitRow(h, positive: true) }
                    }
                    if !topNegativeHabits.isEmpty {
                        Text("HURTERS")
                            .font(StrandFont.overlineScaled(9))
                            .foregroundStyle(StrandPalette.statusCritical)
                            .padding(.top, 4)
                        ForEach(topNegativeHabits) { h in habitRow(h, positive: false) }
                    }
                }
            }
        }
    }

    private func habitRow(_ h: HabitSummary, positive: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(h.name).font(StrandFont.subhead).foregroundStyle(StrandPalette.textPrimary)
                Text(h.detail).font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer()
            Text(h.deltaText)
                .font(StrandFont.headlineNumber)
                .foregroundStyle(positive ? StrandPalette.statusPositive : StrandPalette.statusCritical)
        }
    }

    private var pdfExportCard: some View {
        NoopCard(tint: StrandPalette.accent) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("One-Page PDF Summary")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                    Text("Export a shareable PDF report for any date range.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                Spacer()
                NoopButton("Export PDF", systemImage: "square.and.arrow.up", kind: .secondary) {
                    showPdfExport = true
                }
                .fixedSize()
            }
        }
    }

    // MARK: - Helpers

    private func metricBlock(title: LocalizedStringKey, value: String,
                             delta: (text: String, good: Bool)?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textTertiary)
            Text(value)
                .font(StrandFont.headlineNumber)
                .foregroundStyle(color)
            if let delta {
                Text(delta.text)
                    .font(StrandFont.captionNumber)
                    .foregroundStyle(delta.good ? StrandPalette.statusPositive : StrandPalette.statusCritical)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func zonePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(StrandFont.captionNumber)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    private func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private func sleepConsistencyPct(_ days: [DailyMetric]) -> Double? {
        let mins = days.compactMap(\.totalSleepMin).filter { $0 > 0 }
        guard mins.count >= 3, let avg = mean(mins) else { return nil }
        let within30 = mins.filter { abs($0 - avg) <= 30 }.count
        return (Double(within30) / Double(mins.count)) * 100.0
    }

    private func deltaString(cur: Double?, prev: Double?, unit: String, decimals: Int, higherIsBetter: Bool) -> (text: String, good: Bool)? {
        guard let cur, let prev else { return nil }
        let diff = cur - prev
        let sign = diff >= 0 ? "+" : ""
        let formatted = decimals == 0 ? "\(Int(diff.rounded()))" : String(format: "%.\(decimals)f", diff)
        let good = higherIsBetter ? diff >= 0 : diff <= 0
        return ("\(sign)\(formatted)\(unit) MoM", good)
    }

    private func computeHabits() async {
        let entries = await repo.journalEntries(days: 4000).filter { $0.day.hasPrefix(selectedPrefix) }
        var behaviorDays: [String: Set<String>] = [:]
        for e in entries where e.answeredYes {
            behaviorDays[e.question, default: []].insert(e.day)
        }
        guard !behaviorDays.isEmpty else {
            topPositiveHabits = []
            topNegativeHabits = []
            return
        }
        var recoveryMap: [String: Double] = [:]
        for d in currentDays {
            if let r = d.recovery { recoveryMap[d.day] = r }
        }
        let ranked = EffectRanker.rank(behaviors: behaviorDays, outcomeByDay: recoveryMap, outcome: "Recovery")
        let pos = ranked.filter { $0.effect.delta > 0 }.prefix(3)
        let neg = ranked.filter { $0.effect.delta < 0 }.prefix(3)

        topPositiveHabits = pos.map {
            HabitSummary(id: $0.behavior, name: $0.behavior,
                         deltaText: "+\(Int($0.effect.delta.rounded()))%",
                         detail: "\($0.effect.nWith)d with vs \($0.effect.nWithout)d without")
        }
        topNegativeHabits = neg.map {
            HabitSummary(id: $0.behavior, name: $0.behavior,
                         deltaText: "\(Int($0.effect.delta.rounded()))%",
                         detail: "\($0.effect.nWith)d with vs \($0.effect.nWithout)d without")
        }
    }

    private static let monthPrefixFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f
    }()

    private static let monthTitleFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = .current
        f.dateFormat = "MMMM yyyy"
        return f
    }()
}
