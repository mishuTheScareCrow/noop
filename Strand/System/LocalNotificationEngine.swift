import Foundation
import UserNotifications

/// [ADD-04] Unified cross-platform (iOS & macOS) local notification engine with quiet-hours gating.
/// Does NOT depend on AppKit-only `NotificationSettingsStore`.
/// Integrates BatteryNotifier (< 20%), IllnessNotifier, WindDownNudge, and adds:
///   - Morning Recovery & Sleep ready summary (once sleep finalizes)
///   - Strap Disconnected > 15 min warning
///   - Auto-workout detected notification hook (called by Phase 3)
@MainActor
enum LocalNotificationEngine {

    // MARK: - Persisted Preferences (UserDefaults)

    enum Keys {
        static let quietHoursEnabled = "notifEngine.quietHoursEnabled"
        static let quietStartMinutes = "notifEngine.quietStartMinutes"   // default 22:00 (1320)
        static let quietEndMinutes   = "notifEngine.quietEndMinutes"     // default 07:00 (420)
        static let morningSummaryEnabled = "notifEngine.morningSummaryEnabled"
        static let disconnectAlertEnabled = "notifEngine.disconnectAlertEnabled"
        static let autoWorkoutAlertEnabled = "notifEngine.autoWorkoutAlertEnabled"
        static let batteryAlertsEnabled = "notifEngine.batteryAlertsEnabled"
        static let lastMorningSummaryDay = "notifEngine.lastMorningSummaryDay"
    }

    static var quietHoursEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Keys.quietHoursEnabled) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.quietHoursEnabled) }
    }

    static var quietStartMinutes: Int {
        get { UserDefaults.standard.object(forKey: Keys.quietStartMinutes) as? Int ?? 22 * 60 }
        set { UserDefaults.standard.set(min(max(newValue, 0), 1439), forKey: Keys.quietStartMinutes) }
    }

    static var quietEndMinutes: Int {
        get { UserDefaults.standard.object(forKey: Keys.quietEndMinutes) as? Int ?? 7 * 60 }
        set { UserDefaults.standard.set(min(max(newValue, 0), 1439), forKey: Keys.quietEndMinutes) }
    }

    static var morningSummaryEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Keys.morningSummaryEnabled) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.morningSummaryEnabled) }
    }

    static var disconnectAlertEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Keys.disconnectAlertEnabled) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.disconnectAlertEnabled) }
    }

    static var autoWorkoutAlertEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Keys.autoWorkoutAlertEnabled) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.autoWorkoutAlertEnabled) }
    }

    static var batteryAlertsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Keys.batteryAlertsEnabled) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.batteryAlertsEnabled) }
    }

    // MARK: - Authorization

    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: - Quiet Hours

    /// Returns true if `date` falls within the user's configured quiet hours.
    static func isInQuietHours(now: Date = Date()) -> Bool {
        guard quietHoursEnabled else { return false }
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: now)
        let mins = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let start = quietStartMinutes
        let end = quietEndMinutes
        if start == end { return false }
        if start < end {
            return mins >= start && mins < end
        } else {
            // Spans midnight (e.g. 22:00 -> 07:00)
            return mins >= start || mins < end
        }
    }

    // MARK: - Triggers

    /// (a) Morning Recovery & Sleep ready summary — fires at most once per local day once sleep finalizes.
    static func notifyMorningSummaryIfReady(dayKey: String, recoveryPct: Int?, sleepHours: Double?) {
        guard morningSummaryEnabled, let rec = recoveryPct, !isInQuietHours() else { return }
        guard UserDefaults.standard.string(forKey: Keys.lastMorningSummaryDay) != dayKey else { return }
        UserDefaults.standard.set(dayKey, forKey: Keys.lastMorningSummaryDay)

        let sleepText = sleepHours.map { String(format: " · %.1fh Sleep", $0) } ?? ""
        post(identifier: "noop.morning.\(dayKey)",
             title: String(localized: "Morning Recovery Ready"),
             body: String(localized: "\(rec)% Recovery\(sleepText). Tap to view today's coaching target."))
    }

    /// (b) Strap Disconnected > 15 min warning — schedules a 15-minute delayed local notification on
    /// disconnect, and cancels it immediately if the strap reconnects before 15 minutes elapse.
    private static let disconnectId = "noop.strap.disconnected15m"

    static func scheduleDisconnectWarning() {
        guard disconnectAlertEnabled else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [disconnectId])
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "WHOOP Strap Disconnected")
            content.body = String(localized: "Your strap has been disconnected for over 15 minutes. Open NOOP to reconnect.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 15 * 60, repeats: false)
            center.add(UNNotificationRequest(identifier: disconnectId, content: content, trigger: trigger))
        }
    }

    static func cancelDisconnectWarning() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [disconnectId])
        center.removeDeliveredNotifications(withIdentifiers: [disconnectId])
    }

    /// (c) Auto-workout detected notification hook (called by Phase 3 detector).
    static func notifyAutoWorkoutDetected(durationMinutes: Int, workoutId: String) {
        guard autoWorkoutAlertEnabled, !isInQuietHours() else { return }
        post(identifier: "noop.autoworkout.\(workoutId)",
             title: String(localized: "Activity detected: \(durationMinutes)m"),
             body: String(localized: "Tap to classify and confirm your workout."))
    }

    /// Forward battery updates through `BatteryNotifier` (< 20% low alert) respecting quiet hours.
    static func onBatteryUpdate(pct: Int, charging: Bool?) {
        guard batteryAlertsEnabled, !isInQuietHours() else { return }
        BatteryNotifier.onBatteryUpdate(pct: pct, charging: charging, enabled: true)
    }

    // MARK: - Shared Post Helper

    private static func post(identifier: String, title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
        }
    }
}
