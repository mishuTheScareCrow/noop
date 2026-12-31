import SwiftUI
import StrandDesign
import WhoopStore

/// #590 & [OPT-01] — on-device storage diagnostics, retention policy, and SQLite compaction.
struct StorageView: View {
    @EnvironmentObject var model: AppModel

    @AppStorage(AppModel.storageRetentionDaysKey) private var retentionDays = 90
    @State private var report: AppModel.StorageReport?
    @State private var stats: WhoopStore.StorageStatsReport?
    @State private var loading = true
    @State private var cleaning = false
    @State private var lastCleanedSummary: String?

    var body: some View {
        ScreenScaffold(title: "Storage",
                       subtitle: "Where NOOP's on-device space is going, retention policy, and SQLite compaction.") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                if loading && report == nil {
                    StatePill("Measuring…", tone: .accent, pulsing: true)
                        .staggeredAppear(index: 0)
                } else if let report {
                    breakdownCard(report).staggeredAppear(index: 0)
                    retentionCard.staggeredAppear(index: 1)
                    if let stats, !stats.tables.isEmpty {
                        tableBreakdownCard(stats).staggeredAppear(index: 2)
                    }
                    cleanUpCard(report).staggeredAppear(index: 3)
                } else {
                    DataPendingNote(title: "Storage unavailable",
                                    message: "Couldn't read the local store right now. Try again in a moment.",
                                    symbol: "internaldrive")
                        .staggeredAppear(index: 0)
                }
                explainerCard.staggeredAppear(index: 4)
            }
        }
        .task { await load() }
    }

    // MARK: - Cards

    private func breakdownCard(_ r: AppModel.StorageReport) -> some View {
        StrandCard {
            VStack(alignment: .leading, spacing: NoopMetrics.cardInnerSpacing) {
                Text("On-device footprint")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)

                row(icon: "cylinder.split.1x2",
                    label: "Health database",
                    bytes: r.db,
                    tint: StrandPalette.accent)
                Divider().overlay(StrandPalette.hairline)
                row(icon: "tray.full",
                    label: "Leftover import copies",
                    bytes: r.inbox,
                    tint: r.inbox > 0 ? StrandPalette.statusWarning : StrandPalette.textTertiary,
                    note: r.inbox > 0 ? "Reclaimable" : nil)
                Divider().overlay(StrandPalette.hairline)
                row(icon: "clock.arrow.circlepath",
                    label: "Import temp files",
                    bytes: r.importTemp,
                    tint: r.importTemp > 0 ? StrandPalette.statusWarning : StrandPalette.textTertiary,
                    note: r.importTemp > 0 ? "Reclaimable" : nil)
                Divider().overlay(StrandPalette.hairline)
                row(icon: "arrow.triangle.2.circlepath",
                    label: "Reclaimable SQLite space",
                    bytes: stats?.reclaimableBytes ?? 0,
                    tint: (stats?.reclaimableBytes ?? 0) > 0 ? StrandPalette.statusWarning : StrandPalette.textTertiary,
                    note: (stats?.reclaimableBytes ?? 0) > 0 ? "Reclaimable via VACUUM" : nil)
            }
        }
    }

    private var retentionCard: some View {
        StrandCard {
            VStack(alignment: .leading, spacing: NoopMetrics.cardInnerSpacing) {
                Text("Raw Sample Retention")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text("Daily summaries, sleep sessions, workouts, HRV baselines, and journal entries are kept forever. High-frequency raw samples older than the window are pruned only after their daily summary is verified.")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("Retention", selection: $retentionDays) {
                    Text("30 Days").tag(30)
                    Text("90 Days").tag(90)
                    Text("Forever").tag(0)
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private func tableBreakdownCard(_ s: WhoopStore.StorageStatsReport) -> some View {
        StrandCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Per-Table Breakdown")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                ForEach(s.tables.prefix(8)) { item in
                    HStack {
                        Text(item.table)
                            .font(StrandFont.mono(12))
                            .foregroundStyle(StrandPalette.textPrimary)
                        Spacer()
                        Text("\(item.rowCount) rows")
                            .font(StrandFont.captionNumber)
                            .foregroundStyle(StrandPalette.textTertiary)
                        Text(Self.format(item.estimatedBytes))
                            .font(StrandFont.captionNumber)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .frame(width: 72, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func cleanUpCard(_ r: AppModel.StorageReport) -> some View {
        let reclaimable = r.inbox + r.importTemp + (stats?.reclaimableBytes ?? 0)
        return StrandCard {
            VStack(alignment: .leading, spacing: NoopMetrics.cardInnerSpacing) {
                Text("Compact & Optimize")
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(reclaimable > 0
                     ? "About \(Self.format(reclaimable)) can be reclaimed from import scratch files and SQLite free pages. Daily summaries and journal entries are never removed."
                     : "Database and scratch directories are clean. You can still run compaction after changing retention.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let lastCleanedSummary {
                    Text(lastCleanedSummary)
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.statusPositive)
                }

                Button {
                    Task { await cleanUp() }
                } label: {
                    HStack(spacing: NoopMetrics.space2) {
                        if cleaning { ProgressView().controlSize(.small) }
                        Text(cleaning ? "Compacting & Optimizing…" : "Compact & Optimize Storage")
                    }
                }
                .buttonStyle(NoopButtonStyle(.primary, fullWidth: true))
                .disabled(cleaning)
                .accessibilityLabel("Compact and optimize storage")
            }
        }
    }

    private var explainerCard: some View {
        DataPendingNote(
            title: "Why does this grow?",
            message: "When you import an Apple Health or WHOOP export, iOS hands NOOP a private copy of the file. NOOP reads it, saves your data into the health database, then deletes the copy. Older builds didn't delete every copy. This screen reclaims any that were left behind.",
            symbol: "questionmark.circle")
    }

    // MARK: - Row

    private func row(icon: String, label: LocalizedStringKey, bytes: Int64?,
                     tint: Color, note: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Image(systemName: icon)
                .font(StrandFont.headline)
                .foregroundStyle(tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                if let note {
                    Text(note)
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
            }
            Spacer(minLength: 8)
            Text(bytes.map(Self.format) ?? "—")
                .font(StrandFont.bodyNumber)
                .foregroundStyle(StrandPalette.textSecondary)
        }
    }

    // MARK: - Data

    private func load() async {
        loading = true
        async let r = model.storageReport()
        async let s = model.tableStorageStats()
        report = await r
        stats = await s
        loading = false
    }

    private func cleanUp() async {
        guard !cleaning else { return }
        cleaning = true
        let result = await model.compactAndOptimizeStorage(retentionDays: retentionDays)
        report = result.report
        stats = await model.tableStorageStats()
        let freed = max(0, result.beforeBytes - result.afterBytes)
        lastCleanedSummary = "Compacted \(Self.format(result.beforeBytes)) → \(Self.format(result.afterBytes)) (freed \(Self.format(freed)), pruned \(result.prunedRows) raw rows)."
        cleaning = false
    }

    /// Human byte size, decimal (matches iOS Settings' "Documents & Data" presentation).
    static func format(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return f.string(fromByteCount: bytes)
    }
}
