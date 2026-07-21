import Foundation

/// Accumulates transcript records and produces SpendEstimates on demand.
/// Records are cheap (a few structs per API call), so the raw list is kept —
/// no premature aggregation.
struct SpendRollup {
    private var records: [TranscriptRecord] = []

    mutating func add(_ newRecords: [TranscriptRecord]) {
        records.append(contentsOf: newRecords)
    }

    func estimate(
        pricing: PricingEngine,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> SpendEstimate {
        let today = calendar.startOfDay(for: now)
        guard let weekAgo = calendar.date(byAdding: .day, value: -6, to: today) else {
            return SpendEstimate(
                todayCost: 0, last7DaysCost: 0, perModel: [], dailyCosts: [:],
                priceTableDate: pricing.table.asOf
            )
        }

        var dailyCosts: [Date: Decimal] = [:]
        var todaysRecords: [TranscriptRecord] = []
        for record in records where record.timestamp >= weekAgo {
            let day = calendar.startOfDay(for: record.timestamp)
            dailyCosts[day, default: 0] += pricing.cost(of: record) ?? 0
            if day == today {
                todaysRecords.append(record)
            }
        }

        return SpendEstimate(
            todayCost: dailyCosts[today] ?? 0,
            last7DaysCost: dailyCosts.values.reduce(0, +),
            perModel: perModelUsage(of: todaysRecords, pricing: pricing),
            dailyCosts: dailyCosts,
            priceTableDate: pricing.table.asOf
        )
    }

    private func perModelUsage(
        of records: [TranscriptRecord], pricing: PricingEngine
    ) -> [ModelUsage] {
        var byModel: [String: ModelUsage] = [:]
        for record in records {
            var usage = byModel[record.modelID] ?? ModelUsage(
                modelID: record.modelID,
                displayName: Self.displayName(for: record.modelID),
                inputTokens: 0, outputTokens: 0, estimatedCost: nil
            )
            usage.inputTokens += record.inputTokens
            usage.outputTokens += record.outputTokens
            if let cost = pricing.cost(of: record) {
                usage.estimatedCost = (usage.estimatedCost ?? 0) + cost
            }
            byModel[record.modelID] = usage
        }
        return byModel.values.sorted { ($0.estimatedCost ?? -1) > ($1.estimatedCost ?? -1) }
    }

    static func displayName(for modelID: String) -> String {
        let known: [(prefix: String, name: String)] = [
            ("claude-fable-5", "Fable 5"),
            ("claude-mythos-5", "Mythos 5"),
            ("claude-opus-4-8", "Opus 4.8"),
            ("claude-opus-4-7", "Opus 4.7"),
            ("claude-opus-4-6", "Opus 4.6"),
            ("claude-sonnet-5", "Sonnet 5"),
            ("claude-sonnet-4-6", "Sonnet 4.6"),
            ("claude-haiku-4-5", "Haiku 4.5"),
        ]
        return known.first { modelID.hasPrefix($0.prefix) }?.name ?? modelID
    }
}
