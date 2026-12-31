import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore

// MARK: - [ADD-01] Morning Journal Prompt Modal

/// Customizable morning check-in modal presented once sleep/recovery finalizes if today's
/// journal hasn't been logged yet. Includes the merged Mood check-in ([REM-04]), Yes/No and
/// numeric behavior toggles, a "Customize Behaviors" editor, and Snooze / Dismiss actions.
struct MorningJournalPromptSheet: View {
    @EnvironmentObject var repo: Repository
    @StateObject private var catalog = JournalCatalogStore()

    let dayKey: String
    let recoveryPct: Int?
    let onDismiss: () -> Void
    let onSnooze: () -> Void

    @State private var answers: [String: Bool] = [:]
    @State private var numericAnswers: [String: Double] = [:]
    @State private var selectedMood: Int?
    @State private var customizing = false
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerBanner
                    moodSection
                    behaviorsSection
                }
                .padding(16)
            }
            .background(StrandPalette.surfaceBase.ignoresSafeArea())
            .navigationTitle("Morning Journal")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { onSnooze() }
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { onDismiss() }
                        .foregroundStyle(StrandPalette.accent)
                }
            }
        }
        .task { await loadDay() }
    }

    private var headerBanner: some View {
        NoopCard {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(recoveryPct.map { "\($0)% Recovery Ready" } ?? "Morning Check-In")
                        .font(StrandFont.headline)
                        .foregroundStyle(recoveryPct.map { StrandPalette.recoveryColor(Double($0)) } ?? StrandPalette.textPrimary)
                    Text("Log yesterday's habits and today's mood to quantify what moves your Recovery, Sleep, and HRV.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(customizing ? "Done" : "Customize") {
                    withAnimation(StrandMotion.interactive) { customizing.toggle() }
                }
                .font(StrandFont.caption.weight(.semibold))
                .foregroundStyle(StrandPalette.accent)
                .buttonStyle(.plain)
            }
        }
    }

    private var moodSection: some View {
        NoopCard(tint: StrandPalette.restColor) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("MOOD CHECK-IN")
                        .font(StrandFont.overline)
                        .tracking(StrandFont.overlineTracking)
                        .foregroundStyle(StrandPalette.textSecondary)
                    Spacer()
                    if let m = selectedMood {
                        Text(MoodStore.label(for: m))
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.restColor)
                    }
                }
                HStack(spacing: NoopMetrics.gap) {
                    ForEach(MoodStore.scale, id: \.self) { value in
                        let isSelected = selectedMood == value
                        Button {
                            Task {
                                await repo.saveMood(day: dayKey, value: value)
                                selectedMood = value
                            }
                        } label: {
                            Text(MoodStore.face(for: value))
                                .font(StrandFont.number(22))
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity)
                                .background(Capsule().fill(
                                    isSelected ? StrandPalette.restColor.opacity(0.18) : StrandPalette.surfaceInset))
                                .overlay(Capsule().strokeBorder(
                                    isSelected ? StrandPalette.restBright : StrandPalette.hairline,
                                    lineWidth: isSelected ? 1.5 : 1))
                        }
                        .buttonStyle(LiquidPressStyle())
                    }
                }
            }
        }
    }

    private var behaviorsSection: some View {
        let items = catalog.resolvedItems(imported: [], includeHidden: customizing)
        return NoopCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(customizing ? "CUSTOMIZE BEHAVIORS" : "HABITS & BEHAVIORS")
                    .font(StrandFont.overline)
                    .tracking(StrandFont.overlineTracking)
                    .foregroundStyle(StrandPalette.textSecondary)

                ForEach(items) { item in
                    if customizing {
                        HStack {
                            Text(item.display)
                                .font(StrandFont.body)
                                .foregroundStyle(item.hidden ? StrandPalette.textTertiary : StrandPalette.textPrimary)
                            Spacer()
                            Button(item.hidden ? "Show" : "Hide") {
                                if item.hidden {
                                    catalog.restore(item.canonical)
                                } else {
                                    catalog.remove(item.canonical)
                                }
                            }
                            .font(StrandFont.caption.weight(.semibold))
                            .foregroundStyle(item.hidden ? StrandPalette.statusPositive : StrandPalette.textSecondary)
                            .buttonStyle(.plain)
                        }
                    } else {
                        behaviorRow(item)
                    }
                    if item.id != items.last?.id {
                        Divider().overlay(StrandPalette.hairline)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func behaviorRow(_ item: JournalCatalogItem) -> some View {
        HStack(spacing: 10) {
            Text(item.display)
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if case .numeric = item.kind {
                let current = numericAnswers[item.canonical]
                HStack(spacing: 6) {
                    Button("-") {
                        let next = max(0, (current ?? 0) - 1)
                        Task {
                            await repo.saveJournalNumeric(day: dayKey, question: item.canonical, value: next)
                            numericAnswers[item.canonical] = next
                        }
                    }
                    .buttonStyle(.bordered)
                    Text(current.map { $0 == $0.rounded() ? "\(Int($0))" : String(format: "%.1f", $0) } ?? "0")
                        .font(StrandFont.bodyNumber)
                        .frame(minWidth: 28)
                    Button("+") {
                        let next = (current ?? 0) + 1
                        Task {
                            await repo.saveJournalNumeric(day: dayKey, question: item.canonical, value: next)
                            numericAnswers[item.canonical] = next
                        }
                    }
                    .buttonStyle(.bordered)
                }
            } else {
                yesNoPill("Yes", q: item.canonical, value: true)
                yesNoPill("No", q: item.canonical, value: false)
            }
        }
    }

    private func yesNoPill(_ title: LocalizedStringKey, q: String, value: Bool) -> some View {
        let selected = answers[q] == value
        return Button {
            Task {
                if selected {
                    await repo.clearJournalAnswer(day: dayKey, question: q)
                    answers.removeValue(forKey: q)
                } else {
                    await repo.saveJournalAnswer(day: dayKey, question: q, answeredYes: value)
                    answers[q] = value
                }
            }
        } label: {
            Text(title)
                .font(StrandFont.footnote.weight(.semibold))
                .foregroundStyle(selected ? StrandPalette.onAccentFill : StrandPalette.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(selected ? StrandPalette.accent : StrandPalette.surfaceInset, in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? StrandPalette.accent : StrandPalette.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func loadDay() async {
        guard !loaded else { return }
        loaded = true
        async let a = repo.nativeJournalAnswers(day: dayKey)
        async let n = repo.nativeJournalNumeric(day: dayKey)
        async let m = repo.mood(day: dayKey)
        answers = await a
        numericAnswers = await n
        selectedMood = await m
    }
}

// MARK: - [ADD-01] 30-Day Rolling Delta Impact Cards

/// Computes and displays 30-day rolling delta impact cards (e.g. "+6% Recovery on days with Magnesium")
/// using `EffectRanker` over the last 30 days of journal entries and daily outcomes.
struct RollingHabitImpactSection: View {
    @EnvironmentObject var repo: Repository
    @State private var impacts: [ImpactCardModel] = []

    struct ImpactCardModel: Identifiable {
        let id: String
        let behavior: String
        let outcome: String
        let deltaText: String
        let detail: String
        let isPositive: Bool
        let accent: Color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Habit Impact (30d)", overline: "Correlations")
            if impacts.isEmpty {
                NoopCard {
                    Text("Keep logging your morning journal. Once a habit has enough Yes/No days over the last 30 days, its Recovery, Sleep, and HRV impact appears here.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(impacts) { card in
                    NoopCard {
                        HStack(spacing: 12) {
                            Text(card.deltaText)
                                .font(StrandFont.headlineNumber)
                                .foregroundStyle(card.isPositive ? StrandPalette.statusPositive : StrandPalette.statusCritical)
                                .frame(minWidth: 68, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(card.outcome) on days with \(card.behavior)")
                                    .font(StrandFont.subhead.weight(.semibold))
                                    .foregroundStyle(StrandPalette.textPrimary)
                                Text(card.detail)
                                    .font(StrandFont.caption)
                                    .foregroundStyle(StrandPalette.textTertiary)
                            }
                            Spacer(minLength: 0)
                            Circle()
                                .fill(card.accent)
                                .frame(width: 8, height: 8)
                        }
                    }
                }
            }
        }
        .task(id: repo.refreshSeq) { await compute30DayImpacts() }
    }

    private func compute30DayImpacts() async {
        let entries = await repo.journalEntries(days: 30)
        var behaviorDays: [String: Set<String>] = [:]
        for e in entries where e.answeredYes {
            behaviorDays[e.question, default: []].insert(e.day)
        }
        guard !behaviorDays.isEmpty else { impacts = []; return }

        let recentDays = Array(repo.days.suffix(30))
        var recoveryMap: [String: Double] = [:]
        var sleepMap: [String: Double] = [:]
        var hrvMap: [String: Double] = [:]
        for d in recentDays {
            if let r = d.recovery { recoveryMap[d.day] = r }
            if let s = d.efficiency { sleepMap[d.day] = s }
            if let h = d.avgHrv { hrvMap[d.day] = h }
        }

        let recRanked = EffectRanker.rank(behaviors: behaviorDays, outcomeByDay: recoveryMap, outcome: "Recovery")
        let sleepRanked = EffectRanker.rank(behaviors: behaviorDays, outcomeByDay: sleepMap, outcome: "Sleep")
        let hrvRanked = EffectRanker.rank(behaviors: behaviorDays, outcomeByDay: hrvMap, outcome: "HRV")

        let all = (recRanked + sleepRanked + hrvRanked)
            .sorted { abs($0.effect.cohensD) > abs($1.effect.cohensD) }
            .prefix(5)

        impacts = all.map { r in
            let delta = r.effect.delta
            let sign = delta >= 0 ? "+" : ""
            let unit = r.outcome == "HRV" ? " ms" : "%"
            let deltaText = "\(sign)\(Int(delta.rounded()))\(unit)"
            let accent: Color = {
                switch r.outcome {
                case "Recovery": return StrandPalette.recoveryColor(delta >= 0 ? 80 : 20)
                case "Sleep":    return StrandPalette.restColor
                default:         return StrandPalette.effortColor
                }
            }()
            return ImpactCardModel(
                id: "\(r.behavior)-\(r.outcome)",
                behavior: r.behavior,
                outcome: r.outcome,
                deltaText: deltaText,
                detail: "\(r.leadLagText.capitalized) · \(r.effect.nWith)d with vs \(r.effect.nWithout)d without",
                isPositive: delta >= 0,
                accent: accent
            )
        }
    }
}
