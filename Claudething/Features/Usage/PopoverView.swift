import SwiftUI

/// The detail popover: gauges, spend, per-model table.
struct PopoverView: View {
    let viewModel: UsageViewModel
    let provider: Provider
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            gauges
            Divider()
            SpendSection(
                creditSpend: viewModel.state.creditSpend,
                estimate: viewModel.state.estimate,
                sourceLabel: provider.creditSourceLabel
            )
            if let estimate = viewModel.state.estimate {
                Divider()
                ModelTable(models: estimate.perModel)
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 320)
    }

    private var header: some View {
        HStack {
            Label("claudething", systemImage: "pawprint")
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

    @ViewBuilder
    private var gauges: some View {
        switch viewModel.state.mode {
        case .transcriptOnly:
            Text(provider.signInHint)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .reauthRequired:
            Text(provider.reauthHint)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        case .live, .stale:
            VStack(spacing: 12) {
                ForEach(viewModel.state.limits) { gauge in
                    GaugeRow(gauge: gauge)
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
