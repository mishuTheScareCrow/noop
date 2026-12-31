# NOOP → Official WHOOP Parity & Optimization Spec

> Target: Upgrade `noop` (offline BLE companion for WHOOP 4.0 / 5.0 / MG) to match the official WHOOP app's design, UX, notifications, connectivity, storage efficiency, and optional cloud sync while keeping local SQLite as the source of truth.

---

## 1. Features to ADD

### `[ADD-01]` Daily Habit Journal & Impact Correlations
- **Why:** WHOOP's core retention loop is tagging daily behaviors (caffeine, alcohol, late meal, magnesium, screen time, cold plunge) and quantifying how they move Recovery, Sleep, and HRV.
- **Scope:**
  - Add `journal_entries` and `journal_behaviors` SQLite tables.
  - Add a customizable morning prompt modal with Yes/No and numeric toggles.
  - Compute 30-day rolling delta impact cards (e.g., `+6% Recovery on days with X`).

### `[ADD-02]` Automatic Activity Detection & Confirmation Flow
- **Why:** The official app passively detects sustained HR/accelerometer elevation and surfaces a confirmation sheet rather than forcing manual logging.
- **Scope:**
  - Implement a background sliding-window detector over stored HR + accelerometer frames.
  - Emit a local notification ("Activity detected: 42m — Tap to classify") and open a quick-edit bottom sheet to pick workout type, start/end trim, and notes.

### `[ADD-03]` Health Monitor (5-Metric Baseline Traffic Light)
- **Why:** WHOOP 5.0's Overview includes a Health Monitor tile flagging deviations across Respiratory Rate, SpO₂, Resting Heart Rate, HRV, and Skin Temperature against a personal 30-day range.
- **Scope:**
  - Add a compact 5-row "Within Range / Out of Range" card on the Home Overview with green/orange indicator pills and drill-down trend sparklines.

### `[ADD-04]` Local Notification Engine (Actionable & Quiet-Hours Aware)
- **Why:** Wrist haptics alone aren't enough; polished phone-level notifications anchor the daily rhythm.
- **Scope:** Add a configurable local notification scheduler supporting:
  - Morning Recovery & Sleep ready summary (triggers once sleep finalizes).
  - Optimal Bedtime reminder (calculated from Sleep Need + wake time).
  - Low Battery alert (< 20%) and "Strap Disconnected > 15 min" warning.
  - Workout auto-detected confirmation prompt.

### `[ADD-05]` Home Screen Widgets & Live Status Surface
- **Why:** Users glance at Recovery/Strain/Sleep rings or live HR without opening the app.
- **Scope:**
  - Add a small/medium widget target displaying concentric rings, last sync timestamp, and strap battery %.

### `[ADD-06]` Monthly Performance Assessment (On-Device)
- **Why:** WHOOP delivers a digestible monthly review summarizing sleep consistency, strain balance, HRV trend, and top positive/negative habits.
- **Scope:**
  - Upgrade the existing one-page PDF export into an in-app interactive Monthly Report view with month-over-month deltas.

---

## 2. Features to UPDATE

### `[UPD-01]` Design System & Strict Semantic Color Fluency
- **Why:** Consistent semantic colors let users read biometric state without legends.
- **Scope:** Standardize theme tokens globally:
  - **Recovery:** Green (`#16EC06`, 67–100%), Yellow (`#FFDE00`, 34–66%), Red (`#FF0026`, 1–33%)
  - **Strain:** Electric Blue / Teal (`#0093E7`)
  - **Sleep:** Soft Blue-Grey / Periwinkle (`#7BA1BB`)
  - **Surfaces:** Dark-mode-first charcoal/obsidian (`#0B0E11` canvas, `#151A20` elevated cards, crisp `1px` borders, tabular monospace numerals for all biometrics).

### `[UPD-02]` Progressive Disclosure Home Overview (Tier 1 → Tier 2)
- **Why:** Keep Tier 1 calm and scannable instead of packing every stat tile, sparkline, footer, and live readout onto one screen.
- **Scope:**
  - **Tier 1 (Top of Home):** Triple concentric ring / 3-metric hero (`Sleep`, `Recovery`, `Strain`) + a single bold daily recommendation banner + compact activity cards anchored by a bold duration badge on the left.
  - **Tier 2 (Tap-to-Drill-Down):** Move 14-day sparklines, raw R-R/HR formulas, and granular biometric breakdowns behind tile tap sheets with 7d / 30d / 6m zone charts.

### `[UPD-03]` BLE Connectivity Resilience & Background Sync
- **Why:** Continuous wearable apps depend on silent background reconnection and clear sync status.
- **Scope:**
  - Add a persistent, non-intrusive sync status pill in the top header (`Synced 2m ago`, `Syncing...`, `Catching up X%`, `Disconnected — Tap to retry`).
  - Implement exponential-backoff auto-reconnect on disconnect, Bluetooth state-restoration hooks, and chunked backfill progress indication when the strap has been offline.
  - Add an in-app Battery/Background Optimization checklist screen.

### `[UPD-04]` Sleep & Strain UX Copy (Coaching Tone)
- **Why:** Translate technical numbers (TRIMP, RMSSD, Task Force 1996) into one clear action ("Target 14.2 Strain today based on your 78% Recovery").
- **Scope:**
  - Keep technical methodology visible in an expandable "How this is calculated" info sheet, while keeping primary card copy human, concise, and action-oriented.
  - Add a "Personalized Baseline" progress banner during the first 14–30 days of data.

### `[UPD-05]` Bottom Navigation Architecture
- **Scope:** Consolidate primary tabs to **4 core destinations**:
  - `Home` (Today)
  - `Plan` (Sleep Need, Bedtime, Smart Alarm)
  - `Health` (Health Monitor, Stress, Trends, Journal)
  - `More / Device` (Strap, Automations, Live ~1 Hz, Exports, Storage)

---

## 3. Features to REMOVE / DEMOTE

### `[REM-01]` Demote Desktop-Only / Niche Automations
- Move Mac auto-lock / Shortcut hooks out of primary mobile nav into `Settings → Experimental / Integrations`.

### `[REM-02]` Demote Raw ~1 Hz Frame Stream (`Live`)
- Move raw Bluetooth packet streaming out of the main tab bar into `Device → Diagnostics / Live HR`.

### `[REM-03]` Remove Data-Sources Footer & Algorithm Citations from Dashboard
- Keep the Home dashboard edge-to-edge clean. Move SQLite/Apple Health sync metadata and formula citations into `Settings → Data & Algorithms`.

### `[REM-04]` Consolidate `Mind` into `Journal`
- Merge mood check-in sliders directly into the morning Journal flow so users answer one unified check-in.

---

## 4. Bug Fixes & Infrastructure

### `[FIX-01]` Resolve & Persist Connected Band Name / Model ("Unknown" Fix)
1. Audit the BLE manager / peripheral discovery and connection flow for where device name, model, and firmware strings are populated.
2. Implement a deterministic fallback chain once connected:
   - **a.** Custom WHOOP BLE device-info command response (for firmware/hardware/serial).
   - **b.** Standard BLE Device Information Service (`0x180A`): read Model Number (`0x2A24`), Manufacturer Name (`0x2A29`), Serial Number (`0x2A25`), Hardware Revision (`0x2A27`), and Firmware Revision (`0x2A26`).
   - **c.** Advertisement `CBAdvertisementDataLocalNameKey` / `peripheral.name`.
   - **d.** Prefix-based model inference from the strap ID / serial (`4*` → WHOOP 4.0, `5*` → WHOOP 5.0, `MG*` → WHOOP MG) or the user's selected generation.
3. Persist the resolved `deviceName`, `model`, `serialPrefix`, and `firmwareVersion` in local storage keyed by `peripheral.identifier` so CoreBluetooth reconnects and iOS background state restoration never revert the UI to `"Unknown"`.
4. Never display raw `"Unknown"` if a cached or prefix-inferred model exists; show the inferred label while refreshing metadata in the background.

### `[OPT-01]` Storage Retention & SQLite Compaction (Target: < 150 MB)
1. Audit `WhoopStore` / `Database.swift` (GRDB) and measure row counts & byte sizes per table.
2. Add a Retention Policy setting (default: 30 or 90 days of full-resolution raw data) with safe background pruning:
   - Keep daily rollups, sleep sessions, workouts, recovery/strain scores, HRV summaries, and journal entries forever.
   - After 30–90 days, downsample or prune raw high-frequency rows (`hrSample`, `rrInterval`, `event`, accelerometer/PPG frames) into 1-minute or 5-minute averages after verifying the corresponding daily summary row exists.
3. Add a **"Compact & Optimize Storage"** action in `Settings → Data & Storage` that:
   - Runs `PRAGMA wal_checkpoint(TRUNCATE);` followed by `VACUUM;` (off the main thread, pausing BLE writes briefly so the DB isn't truncated mid-write).
   - Shows current DB size vs. reclaimable space and verifies free space after completion.
4. Delete temporary import files (e.g., Apple Health `export.xml`, CSVs, `.noopbak` staging copies) immediately after import finishes or fails.
5. Ensure backups checkpoint/snapshot cleanly instead of copying a live, actively written SQLite file.

### `[SYNC-01]` Optional Cloud Sync Adapter (Disabled by Default)
- Implement behind a `SyncProvider` interface so local SQLite always remains the source of truth.
- **Default target:** Cloudflare Workers + D1 for small relational rows (daily summaries, journal, workouts, settings), with optional compressed (`.zst`/`.gz`) blob snapshots for cold raw telemetry.
- Enforce client-side encryption before upload, cursor-based incremental push/pull (`updated_at`, `device_id`, `deleted_at`), idempotent upserts, and batching (15–60 min or on Wi-Fi) so single-user daily writes stay well under free-tier caps.
- Never make cloud auth or network reachability a dependency for BLE capture, SQLite migrations, or core UI rendering.