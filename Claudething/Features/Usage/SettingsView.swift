import ServiceManagement
import SwiftUI

/// Menu bar display, launch at login, and notification thresholds.
struct SettingsView: View {
    let viewModel: UsageViewModel
    let updateChecker: UpdateChecker
    @AppStorage("showPercentInMenuBar") private var showPercent = true
    @AppStorage(NotificationSettingsKeys.warning) private var warningThreshold = 75
    @AppStorage(NotificationSettingsKeys.critical) private var criticalThreshold = 90
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Usage provider") {
                Picker("", selection: providerBinding) {
                    ForEach(UsageProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }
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
            Link(billingLinkTitle, destination: billingURL)
                .font(.system(size: 12))
            updateRow
        }
        .padding(16)
        .frame(width: 320)
    }

    @ViewBuilder
    private var updateRow: some View {
        if updateChecker.isUpdateAvailable, let release = updateChecker.latestRelease {
            Link("Update to v\(release.version) available", destination: release.url)
                .font(.system(size: 12))
        } else {
            Text("claudething v\(currentVersion)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            control()
        }
    }

    private var providerBinding: Binding<UsageProvider> {
        Binding(
            get: { viewModel.provider },
            set: { viewModel.selectProvider($0) }
        )
    }

    private var billingLinkTitle: String {
        switch viewModel.provider {
        case .claude: "View usage & billing on Anthropic"
        case .codex: "View Codex usage"
        case .kiro: "View Kiro usage"
        }
    }

    private var billingURL: URL {
        switch viewModel.provider {
        case .claude: URL(string: "https://claude.ai/new#settings/usage")!
        case .codex: URL(string: "https://chatgpt.com/codex/settings/usage")!
        case .kiro: URL(string: "https://app.kiro.dev")!
        }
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
