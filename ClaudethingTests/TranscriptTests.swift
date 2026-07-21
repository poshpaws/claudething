import Foundation
import Testing

@testable import claudething

// MARK: - Fixtures

private let assistantLine = """
{"type":"assistant","timestamp":"2026-07-21T14:32:26.539Z","message":{"model":"claude-fable-5",\
"usage":{"input_tokens":7280,"cache_creation_input_tokens":22271,"cache_read_input_tokens":10901,\
"output_tokens":604,"service_tier":"standard","cache_creation":{"ephemeral_1h_input_tokens":22271,\
"ephemeral_5m_input_tokens":0},"iterations":[{"type":"message"}]}}}
"""

private let queueLine = """
{"type":"queue-operation","operation":"enqueue","timestamp":"2026-07-21T15:54:53.999Z"}
"""

private func record(
    model: String = "claude-fable-5",
    timestamp: String = "2026-07-21T14:32:26.539Z",
    input: Int = 1_000_000,
    output: Int = 0,
    cacheRead: Int = 0,
    cacheWrite5m: Int = 0,
    cacheWrite1h: Int = 0
) -> TranscriptRecord {
    TranscriptRecord(
        timestamp: ISO8601DateFormatter.withFractional.date(from: timestamp)
            ?? ISO8601DateFormatter.plain.date(from: timestamp)!,
        modelID: model,
        inputTokens: input,
        outputTokens: output,
        cacheReadTokens: cacheRead,
        cacheWrite5mTokens: cacheWrite5m,
        cacheWrite1hTokens: cacheWrite1h
    )
}

// MARK: - Record parsing

struct TranscriptRecordTests {
    @Test func parse_assistant_line_extracts_model_and_tokens() throws {
        let rec = try #require(TranscriptRecord.parse(line: assistantLine))
        #expect(rec.modelID == "claude-fable-5")
        #expect(rec.inputTokens == 7280)
        #expect(rec.outputTokens == 604)
        #expect(rec.cacheReadTokens == 10901)
        #expect(rec.cacheWrite1hTokens == 22271)
        #expect(rec.cacheWrite5mTokens == 0)
    }

    @Test func parse_without_ttl_breakdown_treats_cache_creation_as_5m() throws {
        let line = """
        {"type":"assistant","timestamp":"2026-07-21T10:00:00Z","message":{"model":"m",\
        "usage":{"input_tokens":1,"output_tokens":2,"cache_creation_input_tokens":300}}}
        """
        let rec = try #require(TranscriptRecord.parse(line: line))
        #expect(rec.cacheWrite5mTokens == 300)
        #expect(rec.cacheWrite1hTokens == 0)
    }

    @Test(arguments: [queueLine, "not json", "", "{\"type\":\"assistant\"}"])
    func parse_skips_non_usage_lines(line: String) {
        #expect(TranscriptRecord.parse(line: line) == nil)
    }
}

// MARK: - Pricing

struct PricingEngineTests {
    private let engine = PricingEngine(table: PriceTable(
        asOf: Date(timeIntervalSince1970: 0),
        rates: ["claude-fable-5": ModelRates(input: 10, output: 50, cacheRead: 1, cacheWrite5m: 12.5, cacheWrite1h: 20)]
    ))

    @Test func cost_prices_each_token_class_per_mtok() {
        let rec = record(input: 1_000_000, output: 100_000, cacheRead: 500_000, cacheWrite5m: 200_000, cacheWrite1h: 100_000)
        // 10 + 5 + 0.5 + 2.5 + 2 = 20
        #expect(engine.cost(of: rec) == Decimal(20))
    }

    @Test func cost_unknown_model_is_nil() {
        #expect(engine.cost(of: record(model: "claude-mystery-9")) == nil)
    }

    @Test func bundled_price_table_loads_and_covers_current_models() throws {
        let table = try PriceTable.bundled()
        for id in ["claude-fable-5", "claude-opus-4-8", "claude-sonnet-5", "claude-haiku-4-5"] {
            #expect(table.rates[id] != nil, "missing rates for \(id)")
        }
    }
}

// MARK: - Rollup

struct SpendRollupTests {
    private static let now = ISO8601DateFormatter.plain.date(from: "2026-07-21T18:00:00Z")!
    private static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }

    private let engine = PricingEngine(table: PriceTable(
        asOf: Date(timeIntervalSince1970: 0),
        rates: ["claude-fable-5": ModelRates(input: 10, output: 50, cacheRead: 1, cacheWrite5m: 12.5, cacheWrite1h: 20)]
    ))

    @Test func estimate_splits_today_and_seven_days_and_per_model() {
        let records = [
            record(timestamp: "2026-07-21T10:00:00Z", input: 1_000_000),         // today: $10
            record(timestamp: "2026-07-19T10:00:00Z", input: 2_000_000),         // 2 days ago: $20
            record(timestamp: "2026-07-10T10:00:00Z", input: 5_000_000),         // outside 7 days
            record(model: "claude-mystery-9", timestamp: "2026-07-21T11:00:00Z", input: 9),  // unknown price
        ]
        var rollup = SpendRollup()
        rollup.add(records)
        let estimate = rollup.estimate(pricing: engine, now: Self.now, calendar: Self.utcCalendar)

        #expect(estimate.todayCost == 10)
        #expect(estimate.last7DaysCost == 30)
        #expect(estimate.perModel.count == 2)
        let unknown = estimate.perModel.first { $0.modelID == "claude-mystery-9" }
        #expect(unknown?.estimatedCost == nil)
        #expect(unknown?.inputTokens == 9)
        #expect(estimate.dailyCosts.count == 2)
    }

    @Test func per_model_is_today_only_sorted_by_cost() {
        let records = [
            record(timestamp: "2026-07-21T09:00:00Z", input: 1_000_000),
            record(timestamp: "2026-07-15T09:00:00Z", input: 8_000_000),  // not today
        ]
        var rollup = SpendRollup()
        rollup.add(records)
        let estimate = rollup.estimate(pricing: engine, now: Self.now, calendar: Self.utcCalendar)
        #expect(estimate.perModel.count == 1)
        #expect(estimate.perModel[0].inputTokens == 1_000_000)
    }
}

// MARK: - Store discovery

struct TranscriptStoreTests {
    @Test func scan_discovers_jsonl_across_project_directories() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("claudething-store-\(UUID().uuidString)")
        let projectA = root.appendingPathComponent("proj-a")
        let projectB = root.appendingPathComponent("proj-b")
        try FileManager.default.createDirectory(at: projectA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectB, withIntermediateDirectories: true)
        try (assistantLine + "\n").write(
            to: projectA.appendingPathComponent("s1.jsonl"), atomically: true, encoding: .utf8)
        try (assistantLine + "\n" + assistantLine + "\n").write(
            to: projectB.appendingPathComponent("s2.jsonl"), atomically: true, encoding: .utf8)
        try "ignore me".write(
            to: projectB.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)

        let store = TranscriptStore(
            root: root,
            pricing: PricingEngine(table: PriceTable(
                asOf: .distantPast,
                rates: ["claude-fable-5": ModelRates(input: 10, output: 50, cacheRead: 1, cacheWrite5m: 12.5, cacheWrite1h: 20)]
            )),
            now: { ISO8601DateFormatter.plain.date(from: "2026-07-21T18:00:00Z")! }
        )
        let estimate = await store.scanOnce()

        let fable = estimate.perModel.first { $0.modelID == "claude-fable-5" }
        #expect(fable?.inputTokens == 7280 * 3)

        // Second scan: no new bytes, totals unchanged.
        let again = await store.scanOnce()
        #expect(again.perModel.first?.inputTokens == 7280 * 3)
    }
}

// MARK: - Incremental store

struct TranscriptFileReaderTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("claudething-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func reads_new_lines_only_after_offset() async throws {
        let dir = try makeTempDir()
        let file = dir.appendingPathComponent("a.jsonl")
        try (assistantLine + "\n").write(to: file, atomically: true, encoding: .utf8)

        let reader = TranscriptFileReader()
        let first = try reader.readNewRecords(in: file)
        #expect(first.count == 1)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((queueLine + "\n" + assistantLine + "\n").utf8))
        try handle.close()

        let second = try reader.readNewRecords(in: file)
        #expect(second.count == 1)

        let third = try reader.readNewRecords(in: file)
        #expect(third.isEmpty)
    }

    @Test func truncated_file_is_reparsed_from_start() async throws {
        let dir = try makeTempDir()
        let file = dir.appendingPathComponent("b.jsonl")
        try (assistantLine + "\n" + assistantLine + "\n").write(to: file, atomically: true, encoding: .utf8)

        let reader = TranscriptFileReader()
        #expect(try reader.readNewRecords(in: file).count == 2)

        try (assistantLine + "\n").write(to: file, atomically: true, encoding: .utf8)
        #expect(try reader.readNewRecords(in: file).count == 1)
    }

    @Test func partial_trailing_line_is_not_consumed_until_complete() async throws {
        let dir = try makeTempDir()
        let file = dir.appendingPathComponent("c.jsonl")
        let half = String(assistantLine.prefix(50))
        try (assistantLine + "\n" + half).write(to: file, atomically: true, encoding: .utf8)

        let reader = TranscriptFileReader()
        #expect(try reader.readNewRecords(in: file).count == 1)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((String(assistantLine.dropFirst(50)) + "\n").utf8))
        try handle.close()

        #expect(try reader.readNewRecords(in: file).count == 1)
    }
}
