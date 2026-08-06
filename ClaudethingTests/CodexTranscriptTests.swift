import Foundation
import Testing

@testable import claudething

private let tokenCountLine = """
{"timestamp":"2026-08-01T10:00:00.000Z","payload":{"type":"token_count","model":"gpt-5.1-codex","info":{"total_token_usage":{"input_tokens":120,"output_tokens":40,"cached_input_tokens":10}}}}
"""

private let sessionMetaLine = """
{"timestamp":"2026-08-01T09:59:00.000Z","payload":{"type":"session_meta"}}
"""

struct CodexTranscriptRecordTests {
    @Test func parse_token_count_event_yields_record() throws {
        let record = try #require(CodexTranscriptRecord.parse(line: tokenCountLine))
        #expect(record.modelID == "gpt-5.1-codex")
        #expect(record.inputTokens == 120)
        #expect(record.outputTokens == 40)
        #expect(record.cachedInputTokens == 10)
    }

    @Test func parse_non_token_count_event_returns_nil() {
        #expect(CodexTranscriptRecord.parse(line: sessionMetaLine) == nil)
    }

    @Test func parse_malformed_line_returns_nil() {
        #expect(CodexTranscriptRecord.parse(line: "not json") == nil)
    }

    @Test func parse_missing_model_falls_back_to_default() throws {
        let json = """
        {"timestamp":"2026-08-01T10:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":5,"output_tokens":5}}}}
        """
        let record = try #require(CodexTranscriptRecord.parse(line: json))
        #expect(record.modelID == CodexTranscriptRecord.defaultModelID)
    }
}

struct CodexTranscriptFileReaderTests {
    @Test func reads_new_lines_only_after_offset() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("claudething-codex-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("rollout-1.jsonl")
        try Data((tokenCountLine + "\n").utf8).write(to: file)

        let reader = CodexTranscriptFileReader()
        #expect(try reader.readNewRecords(in: file).count == 1)
        #expect(try reader.readNewRecords(in: file).isEmpty)

        let handle = try FileHandle(forWritingTo: file)
        handle.seekToEndOfFile()
        handle.write(Data((tokenCountLine + "\n").utf8))
        try handle.close()

        #expect(try reader.readNewRecords(in: file).count == 1)
    }
}

struct CodexSpendRollupTests {
    @Test func estimate_aggregates_per_model_token_totals_with_no_cost() throws {
        var rollup = CodexSpendRollup()
        let now = Date()
        rollup.add([
            CodexTranscriptRecord(
                timestamp: now, modelID: "gpt-5.1-codex",
                inputTokens: 100, outputTokens: 20, cachedInputTokens: 0
            ),
            CodexTranscriptRecord(
                timestamp: now, modelID: "gpt-5.1-codex",
                inputTokens: 50, outputTokens: 10, cachedInputTokens: 0
            ),
        ])
        let estimate = rollup.estimate(now: now)

        #expect(estimate.perModel.count == 1)
        let model = try #require(estimate.perModel.first)
        #expect(model.inputTokens == 150)
        #expect(model.outputTokens == 30)
        #expect(model.estimatedCost == nil)
        #expect(estimate.todayCost == 0)
        #expect(!estimate.hasPricedUsage)
    }

    @Test func estimate_excludes_records_from_other_days() {
        var rollup = CodexSpendRollup()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        rollup.add([
            CodexTranscriptRecord(
                timestamp: yesterday, modelID: "gpt-5.1-codex",
                inputTokens: 100, outputTokens: 20, cachedInputTokens: 0
            ),
        ])
        let estimate = rollup.estimate()
        #expect(estimate.perModel.isEmpty)
    }
}
