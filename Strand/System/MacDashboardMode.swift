import Foundation

/// Mac is a read-mostly dashboard: it must not steal the WHOOP 5.0 encrypted bond from the iPhone.
/// Default ON on macOS. iPhone ignores this.
enum MacDashboardMode {
    static let key = "mac.dashboardMode"

    static var isEnabled: Bool {
        #if os(macOS)
        if UserDefaults.standard.object(forKey: key) == nil { return true }
        return UserDefaults.standard.bool(forKey: key)
        #else
        return false
        #endif
    }

    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: key)
    }
}
