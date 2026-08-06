import SwiftUI

/// Real credit spend and estimated token cost — separate rows, never merged.
struct SpendSection: View {
    let creditSpend: Money?
    let estimate: SpendEstimate?
    let sourceLabel: String

    var body: some View {
        VStack(spacing: 8) {
            if let creditSpend {
                row(
                    label: "Extra usage credits",
                    caption: "actual, from \(sourceLabel)",
                    value: creditSpend.formatted()
                )
            }
            if let estimate, estimate.hasPricedUsage {
                row(
                    label: "Token cost today",
                    caption: "estimated · prices \(estimate.priceTableDate.formatted(date: .abbreviated, time: .omitted))",
                    value: estimate.todayCost.formatted(.currency(code: "USD"))
                )
            }
        }
    }

    private func row(label: String, caption: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Text(caption)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
        }
    }
}
