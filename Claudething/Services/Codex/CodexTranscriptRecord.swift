import Foundation

/// One priced-in-tokens-only unit of work extracted from a Codex CLI
/// rollout-*.jsonl line. No cache-tier fields — OpenAI's `cached_tokens` is
/// a single flat number, unlike Anthropic's 5m/1h prompt-cache tiers.
struct CodexTranscriptRecord: Equatable {
    var timestamp: Date
    var modelID: String
    var inputTokens: Int
    var outputTokens: Int
    var cachedInputTokens: Int
}

extension CodexTranscriptRecord {
    static let defaultModelID = "codex"

    private struct LineDTO: Decodable {
        struct Payload: Decodable {
            struct Info: Decodable {
                struct TokenUsage: Decodable {
                    let inputTokens: Int?
                    let cachedInputTokens: Int?
                    let outputTokens: Int?

                    enum CodingKeys: String, CodingKey {
                        case inputTokens = "input_tokens"
                        case cachedInputTokens = "cached_input_tokens"
                        case outputTokens = "output_tokens"
                    }
                }

                let totalTokenUsage: TokenUsage?

                enum CodingKeys: String, CodingKey {
                    case totalTokenUsage = "total_token_usage"
                }
            }

            let type: String?
            let model: String?
            let info: Info?
        }

        let timestamp: String?
        let payload: Payload?
    }

    /// Tolerant parse of one rollout-*.jsonl line. Codex's exact schema for
    /// `token_count` events is not publicly documented (the official docs
    /// were unreachable while building this) — this accepts the
    /// `{"timestamp":...,"payload":{"type":"token_count","info":{"total_token_usage":{...}}}}`
    /// shape and returns nil for anything else, the same fail-open contract
    /// as the Claude-side parser (unmatched lines are skipped, not fatal).
    static func parse(line: String) -> CodexTranscriptRecord? {
        guard let dto = try? JSONDecoder().decode(LineDTO.self, from: Data(line.utf8)),
              let raw = dto.timestamp,
              let timestamp = parseDate(raw),
              let payload = dto.payload,
              payload.type == "token_count",
              let usage = payload.info?.totalTokenUsage
        else { return nil }

        return CodexTranscriptRecord(
            timestamp: timestamp,
            modelID: payload.model ?? defaultModelID,
            inputTokens: usage.inputTokens ?? 0,
            outputTokens: usage.outputTokens ?? 0,
            cachedInputTokens: usage.cachedInputTokens ?? 0
        )
    }

    private static func parseDate(_ raw: String) -> Date? {
        ISO8601DateFormatter.withFractional.date(from: raw)
            ?? ISO8601DateFormatter.plain.date(from: raw)
    }
}
