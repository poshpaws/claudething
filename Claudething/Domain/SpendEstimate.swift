import Foundation

/// Transcript-derived cost estimates. Always presented as estimates, never
/// merged with real credit spend.
struct SpendEstimate: Equatable {
    var todayCost: Decimal
    var last7DaysCost: Decimal
    var perModel: [ModelUsage]
    var dailyCosts: [Date: Decimal]
    var priceTableDate: Date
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
