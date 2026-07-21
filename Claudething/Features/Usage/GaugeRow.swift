import SwiftUI

/// One limit gauge: name + percent, tinted bar, reset countdown.
struct GaugeRow: View {
    let gauge: LimitGauge

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .fontWeight(.medium)
                if gauge.isActive {
                    Text("active")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.green.opacity(0.14), in: Capsule())
                        .foregroundStyle(.green)
                }
                Spacer()
                Text("\(gauge.percent)%")
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .font(.system(size: 13))

            ProgressView(value: Double(gauge.percent), total: 100)
                .tint(barTint)

            HStack {
                Text("resets \(gauge.resetsAt.formatted(date: .omitted, time: .shortened))")
                Spacer()
                Text(gauge.resetsAt.formatted(.relative(presentation: .named)))
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
    }

    private var title: String {
        switch gauge.kind {
        case .session: "Session (5 h)"
        case .weeklyAll: "Weekly — all models"
        case .weeklyOpus: "Weekly — Opus"
        case .unknown: gauge.id
        }
    }

    private var barTint: Color {
        switch gauge.severity {
        case .normal: .green
        case .warning: .orange
        case .critical, .limited: .red
        }
    }
}
