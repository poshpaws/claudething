import Foundation
import Testing

@testable import claudething

struct CodexUsageDecoderTests {
    @Test func decode_sums_input_and_output_tokens_across_buckets() throws {
        let json = """
        {"data":[
          {"results":[{"input_tokens":100,"output_tokens":50}]},
          {"results":[{"input_tokens":25,"output_tokens":25},{"input_tokens":10,"output_tokens":0}]}
        ]}
        """
        let snapshot = try CodexUsageDecoder.decode(Data(json.utf8), budget: 1000, fetchedAt: .now)
        let gauge = try #require(snapshot.limits.first)
        #expect(gauge.percent == 21)
        #expect(gauge.kind == .codexDailyTokens)
        #expect(gauge.isActive)
        #expect(snapshot.creditSpend == nil)
    }

    @Test func decode_missing_data_yields_zero_percent() throws {
        let snapshot = try CodexUsageDecoder.decode(Data("{}".utf8), budget: 1000, fetchedAt: .now)
        #expect(snapshot.limits.first?.percent == 0)
    }

    @Test func decode_malformed_json_throws() {
        #expect(throws: (any Error).self) {
            try CodexUsageDecoder.decode(Data("not json".utf8), budget: 1000, fetchedAt: .now)
        }
    }

    @Test(arguments: [
        (0, Severity.normal), (74, Severity.normal), (75, Severity.warning), (89, Severity.warning),
        (90, Severity.critical), (99, Severity.critical), (100, Severity.limited), (150, Severity.limited),
    ])
    func gauge_severity_matches_local_thresholds(percent: Int, expected: Severity) {
        // budget: 100 makes `consumed` equal to the desired percent directly.
        let gauge = CodexUsageDecoder.gauge(consumed: percent, budget: 100)
        #expect(gauge.severity == expected)
        #expect(gauge.percent == percent)
    }

    @Test func gauge_zero_budget_yields_zero_percent_not_divide_by_zero() {
        let gauge = CodexUsageDecoder.gauge(consumed: 500, budget: 0)
        #expect(gauge.percent == 0)
    }
}
