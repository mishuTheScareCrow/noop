# Accessibility and insights gap audit

Baseline audit (Phase 0) against NOOP’s accessibility rules and the insights/interop/trend plan. **Legend:** ✅ meets intent · ⚠️ partial · ❌ gap.

## Rules reference

| # | Rule |
|---|------|
| R1 | Every chart has a **visible text summary** and a **data-table alternative** |
| R2 | **Screen readers** (VoiceOver / TalkBack): meaningful labels, focus order, live-region updates |
| R3 | Optional **haptic / audio sonification** of trends (never sole channel) |
| R4 | **Color-blind-safe** palettes; meaning not by color alone; **WCAG AA** contrast; dynamic type; **reduce motion** |
| R5 | **Voice-readable daily summary** |

---

## Cross-cutting gaps

| Area | R1 | R2 | R3 | R4 | R5 | Notes |
|------|----|----|----|----|-----|-------|
| `ChartCard` (`StrandDesign/Components.swift`) | ❌ | ⚠️ | — | ⚠️ | — | No summary/table slot; callers opt-in to labels |
| `TrendChart` | ⚠️ | ⚠️ | — | ⚠️ | — | One-line VoiceOver summary in init; no table |
| Live sync / analyze complete | — | ❌ | — | — | — | No shared live-region helper |
| Sonification | — | — | ❌ | — | — | Breathe audio only |
| Dynamic type | — | ⚠️ | — | ⚠️ | — | Capped at `.accessibility1` in app roots |
| Reduce motion | — | ⚠️ | — | ⚠️ | — | Used on Today, WeeklyDigest, Hypnogram; not global |
| Color-blind series colors | — | ⚠️ | — | ❌ | — | Recovery/strain ramps; no Okabe–Ito multi-series doc |
| Daily spoken summary | — | — | — | — | ❌ | WeeklyDigest text only |

---

## Screen matrix (primary surfaces)

### macOS / shared SwiftUI (`RootView` destinations)

| Screen | Charts | R1 | R2 | R3 | R4 | R5 | Priority |
|--------|--------|----|----|----|----|-----|----------|
| Today | Score charts, steps, HR sparklines | ❌ | ⚠️ | ❌ | ⚠️ | ❌ | P1 |
| Trends | Multiple `ChartCard` + heat strip | ❌ | ⚠️ | ❌ | ⚠️ | ❌ | P1 |
| Sleep | Hypnogram, stage bars, 30d trend | ⚠️ | ⚠️ | ❌ | ⚠️ | ❌ | P1 |
| Health | Live HR `ChartCard`, vitals grid | ⚠️ | ✅ | ❌ | ⚠️ | ❌ | P1 |
| Strain / Workouts | Lists; detail HR chart | ❌ | ⚠️ | ❌ | ⚠️ | ❌ | P2 |
| Intelligence | Forecast gauge | ⚠️ | ⚠️ | ❌ | ⚠️ | ❌ | P2 |
| Insights | Journal card; correlation cards | ⚠️ | ⚠️ | ❌ | ⚠️ | ❌ | P2 |
| What Moves You (InsightsHub) | Dose curves | ❌ | ✅ | ❌ | ⚠️ | ❌ | P2 |
| Compare | Overlay chart | ❌ | ❌ | ❌ | ⚠️ | ❌ | P2 |
| Metric Explorer | Hero trend chart | ❌ | ⚠️ | ❌ | ⚠️ | ❌ | P2 |
| Stress / Breathe | Histograms, breathing | ⚠️ | ⚠️ | ⚠️ | ⚠️ | ❌ | P3 |
| Rhythm | Experimental waveform | ❌ | ❌ | ❌ | ⚠️ | ❌ | P3 |
| Settings / Data Sources | Mostly forms | ✅ | ⚠️ | — | ✅ | ❌ | P3 |

### iOS (`RootTabView` + More)

Same Swift screens as macOS where shared; tab bar items need **accessibility hints** on More rows (partial). HealthKit sheet: platform copy only on macOS.

### Android (`AppRoot` destinations)

| Screen | Charts | R1 | R2 | R3 | R4 | R5 | Priority |
|--------|--------|----|----|----|----|-----|----------|
| Today | Compose charts | ❌ | ⚠️ | ❌ | ⚠️ | ❌ | P1 |
| Trends | `TrendsScreen` | ❌ | ❌ | ❌ | ⚠️ | ❌ | P1 |
| Sleep | Stage / trend composables | ❌ | ❌ | ❌ | ⚠️ | ❌ | P1 |
| Health | HR chart | ❌ | ⚠️ | ❌ | ⚠️ | ❌ | P1 |
| Insights / InsightsHub | Cards, curves | ❌ | ⚠️ | ❌ | ⚠️ | ❌ | P2 |
| Settings | Heavy `semantics` | ✅ | ✅ | — | ⚠️ | ❌ | P3 |

---

## Insights / analytics gaps (functional)

| Item | Status | Location |
|------|--------|----------|
| Journal tags (alcohol, caffeine, …) | ✅ | `JournalLogCard`, `JournalLog.kt` |
| Lag-aware behavior → outcome | ✅ | `EffectRanker`, `InsightsHubView` |
| Same-day duplicate ranker | ❌ | `InsightsView` still uses `BehaviorInsights.rank` |
| Bootstrap CI on Δ | ❌ | Planned `BehaviorImpactStats` |
| Spearman on lagged pairs | ❌ | Pearson only in `CorrelationEngine` |
| Display floor (8–10 per group) | ⚠️ | Significance at n≥5; UI shows non-sig effects |
| 7/30/90 summary block | ❌ | `TrendsView` has range pills only |
| Seasonality | ❌ | — |
| Generic metric forecast | ❌ | `RecoveryForecaster` on Intelligence only |
| Computed-metrics CSV | ❌ | WHOOP zip only (`CsvExport`) |
| FHIR | — | Out of scope (user choice) |

---

## Interop gaps

| Item | iOS | Android | Gap |
|------|-----|---------|-----|
| Apple Health / Health Connect **read** | `HealthKitBridge` | `HealthConnectImporter` | ✅ |
| **Writeback** (computed only) | `writeBack` ~14d | `HealthConnectWriter` ~60d | ⚠️ Window + metric parity undocumented in UI |
| Last error in Data Sources | `lastError` on bridge | Partial | ⚠️ Surface consistently |
| Export computed metrics | — | — | ❌ `computed_metrics.csv` |

---

## Rollout order (implementation)

1. **P1:** Today, Trends, Sleep, Health — `AccessibleChart` + table disclosure  
2. **P2:** Insights hub, Compare, Metric Explorer, Intelligence forecast  
3. **P3:** Settings, Rhythm, remaining Compose screens  
4. **Global:** `DailySummaryEngine` + TTS; optional `TrendSonification`; live-region helper  

This document is updated when rollout completes per screen (checkbox in PR description).
