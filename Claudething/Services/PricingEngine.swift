import Foundation

/// Per-MTok rates for one model, in USD.
struct ModelRates: Equatable, Decodable {
    var input: Decimal
    var output: Decimal
    var cacheRead: Decimal
    var cacheWrite5m: Decimal
    var cacheWrite1h: Decimal
}

/// Model id → rates, with the vintage shown next to every estimate in the UI.
struct PriceTable: Equatable, Decodable {
    var asOf: Date
    var rates: [String: ModelRates]

    static func bundled() throws -> PriceTable {
        guard let url = Bundle.main.url(forResource: "model-prices", withExtension: "json")
            ?? Bundle(for: BundleToken.self).url(forResource: "model-prices", withExtension: "json")
        else { throw CocoaError(.fileNoSuchFile) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(PriceTable.self, from: Data(contentsOf: url))
    }
}

private final class BundleToken {}

private let tokensPerMTok = Decimal(1_000_000)

/// Prices transcript records. Unknown models cost nil — never guess a price.
struct PricingEngine {
    let table: PriceTable

    func cost(of record: TranscriptRecord) -> Decimal? {
        guard let rates = table.rates[record.modelID] else { return nil }
        let total =
            Decimal(record.inputTokens) * rates.input
            + Decimal(record.outputTokens) * rates.output
            + Decimal(record.cacheReadTokens) * rates.cacheRead
            + Decimal(record.cacheWrite5mTokens) * rates.cacheWrite5m
            + Decimal(record.cacheWrite1hTokens) * rates.cacheWrite1h
        return total / tokensPerMTok
    }
}
