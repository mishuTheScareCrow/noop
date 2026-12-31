import SwiftUI
import StrandDesign
#if canImport(UIKit)
import UIKit
#endif

/// [UPD-03] In-app Battery & Background Optimization checklist screen.
/// Guides the user through OS-level settings that keep CoreBluetooth state restoration,
/// background backfill, and local notifications reliable.
struct BackgroundOptimizationView: View {
    @EnvironmentObject private var live: LiveState
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var bgRefreshStatusText = Self.currentBackgroundRefreshLabel()

    var body: some View {
        ScreenScaffold(title: "Background & Battery",
                       subtitle: "Keep Bluetooth sync and alerts reliable when NOOP is in the background.",
                       topBackground: liquidScaffoldSky()) {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
                checklistCard
                #if os(iOS)
                openSettingsButton
                #endif
            }
        }
        .onAppear {
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            bgRefreshStatusText = Self.currentBackgroundRefreshLabel()
        }
    }

    private var checklistCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 14) {
                checklistRow(
                    title: "Bluetooth Connection",
                    detail: live.connected
                        ? "Connected and ready for background state restoration."
                        : "Ensure Bluetooth is on and the strap is within range.",
                    ok: live.connected
                )
                Divider().overlay(StrandPalette.hairline)
                checklistRow(
                    title: "Background App Refresh",
                    detail: "Status: \(bgRefreshStatusText). Keep enabled so iOS wakes NOOP for strap sync.",
                    ok: bgRefreshStatusText == "Enabled"
                )
                Divider().overlay(StrandPalette.hairline)
                checklistRow(
                    title: "Low Power Mode",
                    detail: lowPowerMode
                        ? "Low Power Mode is ON — iOS throttles background BLE sync and notifications."
                        : "Low Power Mode is OFF — background sync runs unimpeded.",
                    ok: !lowPowerMode
                )
                Divider().overlay(StrandPalette.hairline)
                checklistRow(
                    title: "Single Encrypted Bond",
                    detail: "Keep the official WHOOP app force-quit or unbonded on this phone so it doesn't steal the strap's encrypted BLE link.",
                    ok: live.encryptedBond
                )
            }
        }
    }

    private func checklistRow(title: LocalizedStringKey, detail: String, ok: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 18))
                .foregroundStyle(ok ? StrandPalette.statusPositive : StrandPalette.statusWarning)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text(detail)
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    #if os(iOS)
    private var openSettingsButton: some View {
        NoopButton("Open iOS Settings", systemImage: "gearshape.fill", kind: .primary, fullWidth: true) {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
    #endif

    private static func currentBackgroundRefreshLabel() -> String {
        #if os(iOS)
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: return "Enabled"
        case .denied:    return "Denied"
        case .restricted: return "Restricted"
        @unknown default: return "Unknown"
        }
        #else
        return "macOS (Always On)"
        #endif
    }
}
