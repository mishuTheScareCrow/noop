#if !os(watchOS)
// AccessibleChart uses ChartCard + optional data-table toggle. Excluded on watchOS (same as TrendChart).

import SwiftUI

// AccessibleChart — visible text summary + optional data table + VoiceOver descriptor.

public struct AccessibleChart<ChartBody: View, Footer: View>: View {
    let title: LocalizedStringKey
    var subtitle: String? = nil
    var trailing: String? = nil
    var height: CGFloat = NoopMetrics.chartHeight
    var tint: Color? = nil
    let summary: String
    let table: [(date: String, value: String)]
    let accessibilityChartDescriptor: String
    @ViewBuilder let chart: () -> ChartBody
    @ViewBuilder let footer: () -> Footer

    @State private var showTable = false

    public init(title: LocalizedStringKey,
                subtitle: String? = nil,
                trailing: String? = nil,
                height: CGFloat = NoopMetrics.chartHeight,
                tint: Color? = nil,
                summary: String,
                table: [(date: String, value: String)] = [],
                accessibilityChartDescriptor: String,
                @ViewBuilder chart: @escaping () -> ChartBody,
                @ViewBuilder footer: @escaping () -> Footer = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
        self.height = height
        self.tint = tint
        self.summary = summary
        self.table = table
        self.accessibilityChartDescriptor = accessibilityChartDescriptor
        self.chart = chart
        self.footer = footer
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            Text(summary)
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if !table.isEmpty {
                Button(showTable ? String(localized: "Hide data table") : String(localized: "Show data table")) {
                    showTable.toggle()
                }
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.accent)
                .buttonStyle(.plain)
                if showTable {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(table.enumerated()), id: \.offset) { _, row in
                            HStack {
                                Text(row.date).font(StrandFont.caption)
                                Spacer()
                                Text(row.value).font(StrandFont.captionNumber)
                            }
                            .foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                }
            }
            ChartCard(title: title, subtitle: subtitle, trailing: trailing,
                      height: height, tint: tint, chart: chart, footer: footer)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityChartDescriptor)
        .accessibilityHint(summary)
    }
}
#endif
