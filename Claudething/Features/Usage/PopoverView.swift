import SwiftUI

/// The detail popover: gauges, spend, per-model table.
struct PopoverView: View {
    let viewModel: UsageViewModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            providerPicker
            gauges
            if viewModel.provider == .claude {
                Divider()
                SpendSection(
                    creditSpend: viewModel.state.creditSpend,
                    estimate: viewModel.state.estimate
                )
                if let estimate = viewModel.state.estimate {
                    Divider()
                    ModelTable(models: estimate.perModel)
                }
            } else if viewModel.state.tokenActivity != nil || viewModel.state.creditUsage != nil {
                Divider()
                CodexActivitySection(
                    activity: viewModel.state.tokenActivity,
                    creditUsage: viewModel.state.creditUsage
                )
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 320)
        .animation(nil, value: viewModel.provider)
        .animation(nil, value: viewModel.state.mode)
    }

    private var header: some View {
        HStack {
            Label("claudething", systemImage: viewModel.provider.systemImage)
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            if let updated = viewModel.state.lastUpdated {
                Text("updated \(updated.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
    }

    private var providerPicker: some View {
        Picker("Provider", selection: providerBinding) {
            ForEach(UsageProvider.allCases) { provider in
                Text(provider.displayName).tag(provider)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var providerBinding: Binding<UsageProvider> {
        Binding(
            get: { viewModel.provider },
            set: { viewModel.selectProvider($0) }
        )
    }

    @ViewBuilder
    private var gauges: some View {
        switch viewModel.state.mode {
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading \(viewModel.provider.displayName) usage…")
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        case .transcriptOnly:
            Text("Sign in via Claude Code to see limits.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .reauthRequired:
            Text("Open Claude Code to re-authenticate.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .unavailable(let message):
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .live, .stale:
            if viewModel.state.limits.isEmpty {
                Text("No usage-limit windows reported.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 12) {
                    ForEach(viewModel.state.limits) { gauge in
                        GaugeRow(gauge: gauge)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings…") {
                // LSUIElement apps don't get an activation policy that
                // raises new windows automatically — without this the
                // Settings window opens behind everything else.
                NSApp.activate(ignoringOtherApps: true)
                openSettings()
            }
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
    }
}
