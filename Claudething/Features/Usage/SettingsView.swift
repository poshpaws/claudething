import ServiceManagement
import SwiftUI

/// Minimal settings: menu bar percent text and launch at login.
/// Thresholds and poll interval arrive with tasks 7–8.
struct SettingsView: View {
    @AppStorage("showPercentInMenuBar") private var showPercent = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Toggle("Show percentage in menu bar", isOn: $showPercent)
            Toggle("Launch at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, enabled in
                    updateLaunchAtLogin(enabled)
                }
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
