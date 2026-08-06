import Foundation

/// Transcript-derived cost estimates. Always presented as estimates, never
/// merged with real credit spend.
struct SpendEstimate: Equatable {
    var todayCost: Decimal
    var last7DaysCost: Decimal
    var perModel: [ModelUsage]
    var dailyCosts: [Date: Decimal]
    var priceTableDate: Date

    /// False for providers with no bundled price table (e.g. Codex) — lets
    /// the UI hide the $ cost row instead of showing a fabricated $0.00.
    var hasPricedUsage: Bool {
        perModel.contains { $0.estimatedCost != nil }
    }
}

/// Token usage for one model, today.
struct ModelUsage: Equatable, Identifiable {
    var id: String { modelID }
    var modelID: String
    var displayName: String
    var inputTokens: Int
    var outputTokens: Int
    /// nil when the model is missing from the price table — rendered as "—".
    var estimatedCost: Decimal?
}
