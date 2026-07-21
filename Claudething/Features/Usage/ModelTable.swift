import SwiftUI

/// Per-model token usage today, from transcript estimates.
struct ModelTable: View {
    let models: [ModelUsage]

    var body: some View {
        Grid(alignment: .leading, verticalSpacing: 4) {
            GridRow {
                header("Model · today")
                header("In").gridColumnAlignment(.trailing)
                header("Out").gridColumnAlignment(.trailing)
                header("Est.").gridColumnAlignment(.trailing)
            }
            Divider()
            ForEach(models) { model in
                GridRow {
                    Text(model.displayName)
                        .font(.system(size: 12, weight: .medium))
                    cell(compact(model.inputTokens))
                    cell(compact(model.outputTokens))
                    cell(model.estimatedCost?.formatted(.currency(code: "USD")) ?? "—")
                }
            }
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
            .textCase(.uppercase)
    }

    private func cell(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, design: .monospaced))
    }

    private func compact(_ tokens: Int) -> String {
        tokens.formatted(.number.notation(.compactName).precision(.significantDigits(2)))
    }
}
