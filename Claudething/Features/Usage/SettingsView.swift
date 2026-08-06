import ServiceManagement
import SwiftUI

/// Provider selection, menu bar display, launch at login, and notification
/// thresholds.
struct SettingsView: View {
    @AppStorage(Provider.storageKey) private var selectedProvider = Provider.claude
    @AppStorage("showPercentInMenuBar") private var showPercent = true
    @AppStorage(NotificationSettingsKeys.warning) private var warningThreshold = 75
    @AppStorage(NotificationSettingsKeys.critical) private var criticalThreshold = 90
    @AppStorage(CodexBudgetSettingsKeys.dailyTokenBudget) private var codexDailyBudget =
        CodexBudgetSettings.defaultDailyBudget
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var codexAdminKeyInput = ""
    @State private var hasStoredCodexAdminKey = false
    @State private var codexAdminKeyError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Provider", selection: $selectedProvider) {
                ForEach(Provider.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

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

            if selectedProvider == .codex {
                Divider()
                codexSection
            }

            Divider()
            Link(
                "View usage & billing on \(selectedProvider.creditSourceLabel)",
                destination: selectedProvider.billingURL
            )
            .font(.system(size: 12))
        }
        .padding(16)
        .frame(width: 340)
        .onAppear(perform: refreshCodexAdminKeyStatus)
    }

    private var codexSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            row("Daily token budget") {
                TextField("", value: $codexDailyBudget, format: .number)
                    .frame(width: 90)
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
            }

            HStack {
                SecureField(
                    hasStoredCodexAdminKey ? "Key saved — paste to replace" : "OpenAI Admin API key",
                    text: $codexAdminKeyInput
                )
                Button(hasStoredCodexAdminKey ? "Update" : "Save") {
                    saveCodexAdminKey()
                }
                .disabled(codexAdminKeyInput.isEmpty)
                if hasStoredCodexAdminKey {
                    Button("Remove") { removeCodexAdminKey() }
                }
            }

            if let codexAdminKeyError {
                Text(codexAdminKeyError)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
            }

            Text("Needs an Admin key (Organization → API keys → Admin keys), not a regular project key — the Codex CLI's own sign-in can't read organization usage.")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            control()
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

    private func refreshCodexAdminKeyStatus() {
        hasStoredCodexAdminKey = (try? CodexAdminKeyStore().credential()) != nil
    }

    private func saveCodexAdminKey() {
        do {
            try CodexAdminKeyStore().save(codexAdminKeyInput)
            codexAdminKeyInput = ""
            codexAdminKeyError = nil
            hasStoredCodexAdminKey = true
        } catch {
            codexAdminKeyError = "Couldn't save key to Keychain."
        }
    }

    private func removeCodexAdminKey() {
        do {
            try CodexAdminKeyStore().clear()
            codexAdminKeyError = nil
            hasStoredCodexAdminKey = false
        } catch {
            codexAdminKeyError = "Couldn't remove key from Keychain."
        }
    }
}
