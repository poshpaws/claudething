import SwiftUI

/// Menu bar entry point. LSUIElement app — no Dock icon; all UI lives in the
/// MenuBarExtra popover and the Settings scene.
@main
struct ClaudethingApp: App {
    @State private var viewModel = AppContainer.makeUsageViewModel()
    @State private var updateChecker = AppContainer.makeUpdateChecker()
    @AppStorage("showPercentInMenuBar") private var showPercent = true

    var body: some Scene {
        MenuBarExtra("claudething", systemImage: iconName) {
            PopoverView(viewModel: viewModel)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(viewModel: viewModel, updateChecker: updateChecker)
        }
    }

    private var menuBarLabel: some View {
        HStack(spacing: 3) {
            Image(systemName: iconName)
            if showPercent, let percent = viewModel.state.activePercent {
                Text("\(percent)%")
                    .monospacedDigit()
            }
        }
    }

    private var iconName: String {
        switch viewModel.state.worstActiveSeverity {
        case .normal: viewModel.provider.systemImage
        case .warning, .critical:
            viewModel.provider == .claude ? "pawprint.fill" : "exclamationmark.triangle.fill"
        case .limited: "nosign"
        }
    }
}
