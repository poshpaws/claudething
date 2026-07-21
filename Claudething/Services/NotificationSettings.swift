import Foundation

/// UserDefaults-backed thresholds, readable outside SwiftUI (the view model
/// needs them on every poll) and editable from SettingsView via @AppStorage
/// on the same keys.
enum NotificationSettingsKeys {
    static let warning = "notifyThresholdWarning"
    static let critical = "notifyThresholdCritical"
}

enum NotificationSettings {
    static func currentThresholds() -> [Int] {
        let defaults = UserDefaults.standard
        let warning = defaults.object(forKey: NotificationSettingsKeys.warning) as? Int ?? 75
        let critical = defaults.object(forKey: NotificationSettingsKeys.critical) as? Int ?? 90
        return [warning, critical]
    }
}
