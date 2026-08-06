import Foundation

/// Accumulates Codex transcript records into the same SpendEstimate shape
/// Claude uses, but with no cost — there's no bundled OpenAI price table, so
/// estimatedCost stays nil throughout (SpendEstimate.hasPricedUsage lets the
/// UI hide the $ row rather than show a fabricated $0.00).
struct CodexSpendRollup {
    private var records: [CodexTranscriptRecord] = []

    mutating func add(_ newRecords: [CodexTranscriptRecord]) {
        records.append(contentsOf: newRecords)
    }

    func estimate(now: Date = Date(), calendar: Calendar = .current) -> SpendEstimate {
        let today = calendar.startOfDay(for: now)
        let todaysRecords = records.filter { calendar.isDate($0.timestamp, inSameDayAs: today) }
        return SpendEstimate(
            todayCost: 0,
            last7DaysCost: 0,
            perModel: perModelUsage(of: todaysRecords),
            dailyCosts: [:],
            priceTableDate: .distantPast
        )
    }

    private func perModelUsage(of records: [CodexTranscriptRecord]) -> [ModelUsage] {
        var byModel: [String: ModelUsage] = [:]
        for record in records {
            var usage = byModel[record.modelID] ?? ModelUsage(
                modelID: record.modelID,
                displayName: record.modelID,
                inputTokens: 0, outputTokens: 0, estimatedCost: nil
            )
            usage.inputTokens += record.inputTokens
            usage.outputTokens += record.outputTokens
            byModel[record.modelID] = usage
        }
        return byModel.values.sorted { $0.inputTokens + $0.outputTokens > $1.inputTokens + $1.outputTokens }
    }
}
