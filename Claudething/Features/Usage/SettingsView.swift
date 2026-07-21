import ServiceManagement
import SwiftUI

/// Menu bar display, launch at login, and notification thresholds.
struct SettingsView: View {
    @AppStorage("showPercentInMenuBar") private var showPercent = true
    @AppStorage(NotificationSettingsKeys.warning) private var warningThreshold = 75
    @AppStorage(NotificationSettingsKeys.critical) private var criticalThreshold = 90
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Toggle("Show percentage in menu bar", isOn: $showPercent)
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    updateLaunchAtLogin(enabled)
                }
            Stepper(
                "Warning at \(warningThreshold)%",
                value: $warningThreshold, in: 10...criticalThreshold - 1, step: 5
            )
            Stepper(
                "Critical at \(criticalThreshold)%",
                value: $criticalThreshold, in: warningThreshold + 1...99, step: 5
            )
        }
        .padding(16)
        .frame(width: 320)
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
