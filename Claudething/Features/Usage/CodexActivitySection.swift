import SwiftUI

struct CodexActivitySection: View {
    let activity: TokenActivity?
    let creditUsage: CreditUsage?

    var body: some View {
        VStack(spacing: 8) {
            if let creditUsage {
                row(
                    label: "Credits used",
                    caption: creditCaption(creditUsage),
                    value: "\(number(creditUsage.used)) / \(number(creditUsage.limit))"
                )
            }
            if let activity {
                row(
                    label: "Tokens today",
                    caption: streakCaption(activity.currentStreakDays),
                    value: compact(activity.todayTokens)
                )
                if let lifetime = activity.lifetimeTokens {
                    row(label: "Lifetime tokens", caption: "Codex account", value: compact(lifetime))
                }
                if let peak = activity.peakDailyTokens {
                    row(label: "Peak day", caption: "all time", value: compact(peak))
                }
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

    private func compact(_ tokens: Int64) -> String {
        tokens.formatted(.number.notation(.compactName).precision(.significantDigits(3)))
    }

    private func number(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    private func creditCaption(_ usage: CreditUsage) -> String {
        let reset = "resets \(usage.resetsAt.formatted(date: .abbreviated, time: .omitted))"
        guard let planName = usage.planName, !planName.isEmpty else { return reset }
        return "\(planName) · \(reset)"
    }

    private func streakCaption(_ days: Int64?) -> String {
        guard let days, days > 0 else { return "daily account activity" }
        return "\(days) day streak"
    }
}
