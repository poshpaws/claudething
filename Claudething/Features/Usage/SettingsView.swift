import ServiceManagement
import SwiftUI

/// Menu bar display, launch at login, and notification thresholds.
struct SettingsView: View {
    @AppStorage("showPercentInMenuBar") private var showPercent = true
    @AppStorage(NotificationSettingsKeys.warning) private var warningThreshold = 75
    @AppStorage(NotificationSettingsKeys.critical) private var criticalThreshold = 90
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Show percentage in menu bar") {
                Toggle("", isOn: $showPercent).labelsHidden()
            }
            row("Launch at login") {
                Toggle("", isOn: $launchAtLogin).labelsHidden()
                    .onChange(of: launchAtLogin) { _, enabled in
                        updateLaunchAtLogin(enabled)
                    }
            }
            row("Warning at \(warningThreshold)%") {
                Stepper("", value: $warningThreshold, in: 10...criticalThreshold - 1, step: 5)
                    .labelsHidden()
            }
            row("Critical at \(criticalThreshold)%") {
                Stepper("", value: $criticalThreshold, in: warningThreshold + 1...99, step: 5)
                    .labelsHidden()
            }
            Divider()
            Link("View usage & billing on Anthropic", destination: Self.billingURL)
                .font(.system(size: 12))
        }
        .padding(16)
        .frame(width: 320)
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            control()
        }
    }

    private static let billingURL = URL(string: "https://claude.ai/new#settings/usage")!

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
