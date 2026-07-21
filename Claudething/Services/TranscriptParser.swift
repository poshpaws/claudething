import Foundation

extension ISO8601DateFormatter {
    /// Transcript timestamps carry fractional seconds ("2026-07-21T14:32:26.539Z").
    /// nonisolated(unsafe): configured once here, then only read —
    /// ISO8601DateFormatter is thread-safe for parsing.
    nonisolated(unsafe) static let withFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) static let plain = ISO8601DateFormatter()
}

/// One priced unit of work extracted from a transcript JSONL line.
struct TranscriptRecord: Equatable {
    var timestamp: Date
    var modelID: String
    var inputTokens: Int
    var outputTokens: Int
    var cacheReadTokens: Int
    var cacheWrite5mTokens: Int
    var cacheWrite1hTokens: Int
}

extension TranscriptRecord {
    private struct LineDTO: Decodable {
        struct Message: Decodable {
            let model: String?
            let usage: Usage?
        }

        struct Usage: Decodable {
            struct CacheCreation: Decodable {
                let ephemeral5m: Int?
                let ephemeral1h: Int?

                enum CodingKeys: String, CodingKey {
                    case ephemeral5m = "ephemeral_5m_input_tokens"
                    case ephemeral1h = "ephemeral_1h_input_tokens"
                }
            }

            let inputTokens: Int?
            let outputTokens: Int?
            let cacheReadInputTokens: Int?
            let cacheCreationInputTokens: Int?
            let cacheCreation: CacheCreation?

            enum CodingKeys: String, CodingKey {
                case inputTokens = "input_tokens"
                case outputTokens = "output_tokens"
                case cacheReadInputTokens = "cache_read_input_tokens"
                case cacheCreationInputTokens = "cache_creation_input_tokens"
                case cacheCreation = "cache_creation"
            }
        }

        let type: String?
        let timestamp: String?
        let message: Message?
    }

    /// Tolerant parse of one JSONL line. Returns nil for anything that is not
    /// an assistant record carrying usage — the caller skips and moves on.
    static func parse(line: String) -> TranscriptRecord? {
        // Explicit CodingKeys throughout — .convertFromSnakeCase mangles
        // digit-leading components like "1h".
        guard let dto = try? JSONDecoder().decode(LineDTO.self, from: Data(line.utf8)),
              dto.type == "assistant",
              let raw = dto.timestamp,
              let timestamp = parseDate(raw),
              let message = dto.message,
              let model = message.model,
              let usage = message.usage
        else { return nil }

        let totalCacheWrite = usage.cacheCreationInputTokens ?? 0
        let write1h = usage.cacheCreation?.ephemeral1h
        let write5m = usage.cacheCreation?.ephemeral5m
        return TranscriptRecord(
            timestamp: timestamp,
            modelID: model,
            inputTokens: usage.inputTokens ?? 0,
            outputTokens: usage.outputTokens ?? 0,
            cacheReadTokens: usage.cacheReadInputTokens ?? 0,
            // No TTL breakdown → assume the cheaper 5m bucket.
            cacheWrite5mTokens: write5m ?? (write1h == nil ? totalCacheWrite : 0),
            cacheWrite1hTokens: write1h ?? 0
        )
    }

    private static func parseDate(_ raw: String) -> Date? {
        ISO8601DateFormatter.withFractional.date(from: raw)
            ?? ISO8601DateFormatter.plain.date(from: raw)
    }
}
