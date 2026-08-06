import SwiftUI

/// Menu bar entry point. LSUIElement app — no Dock icon; all UI lives in the
/// MenuBarExtra popover and the Settings scene.
@main
struct ClaudethingApp: App {
    @State private var claudeViewModel = AppContainer.makeUsageViewModel(for: .claude)
    @State private var codexViewModel = AppContainer.makeUsageViewModel(for: .codex)
    @AppStorage("showPercentInMenuBar") private var showPercent = true
    @AppStorage(Provider.storageKey) private var selectedProvider = Provider.claude

    private var activeViewModel: UsageViewModel {
        selectedProvider == .claude ? claudeViewModel : codexViewModel
    }

    var body: some Scene {
        MenuBarExtra("claudething", systemImage: iconName) {
            PopoverView(viewModel: activeViewModel, provider: selectedProvider)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }

    private var menuBarLabel: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
            if showPercent, let percent = activeViewModel.state.activePercent {
                Text("\(percent)%")
                    .monospacedDigit()
            }
        }
    }

    private var iconName: String {
        switch activeViewModel.state.worstActiveSeverity {
        case .normal: "pawprint"
        case .warning, .critical: "pawprint.fill"
        case .limited: "nosign"
        }
    }
}
