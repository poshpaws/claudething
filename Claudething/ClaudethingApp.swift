import SwiftUI

/// Menu bar entry point. LSUIElement app — no Dock icon; all UI lives in the
/// MenuBarExtra popover and the Settings scene.
@main
struct ClaudethingApp: App {
    @State private var viewModel = AppContainer.makeUsageViewModel()
    @AppStorage("showPercentInMenuBar") private var showPercent = true

    var body: some Scene {
        MenuBarExtra("claudething", systemImage: iconName) {
            PopoverView(viewModel: viewModel)
                .task {
                    viewModel.apply(estimate: PreviewData.estimate)
                }
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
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
        case .normal: "pawprint"
        case .warning, .critical: "pawprint.fill"
        case .limited: "nosign"
        }
    }
}
