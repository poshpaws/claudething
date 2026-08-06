import Foundation

/// OpenAI's usage endpoint reports raw consumption, not a plan-tied severity
/// the way Anthropic's does — these are local thresholds against the user's
/// own configured budget (CodexBudgetSettings).
enum CodexGaugeThresholds {
    static let warning = 75
    static let critical = 90
}

/// Tolerant decoder for `GET /v1/organization/usage/completions`. Schema
/// assumed from public docs snippets — OpenAI's official reference pages
/// returned 403/404 on fetch, so this could not be verified against the
/// real spec: `{"data":[{"results":[{"input_tokens","output_tokens"}]}]}`.
/// Decodes only the fields used, everything optional, so a wrong guess
/// yields a zero-consumption gauge rather than a crash.
enum CodexUsageDecoder {
    private struct ResponseDTO: Decodable {
        struct Bucket: Decodable {
            struct Result: Decodable {
                let inputTokens: Int?
                let outputTokens: Int?

                enum CodingKeys: String, CodingKey {
                    case inputTokens = "input_tokens"
                    case outputTokens = "output_tokens"
                }
            }

            let results: [Result]?
        }

        let data: [Bucket]?
    }

    static func decode(_ data: Data, budget: Int, fetchedAt: Date) throws -> UsageSnapshot {
        let dto = try JSONDecoder().decode(ResponseDTO.self, from: data)
        let consumed = (dto.data ?? []).flatMap { $0.results ?? [] }
            .reduce(0) { $0 + ($1.inputTokens ?? 0) + ($1.outputTokens ?? 0) }
        return UsageSnapshot(
            limits: [gauge(consumed: consumed, budget: budget)], creditSpend: nil, fetchedAt: fetchedAt
        )
    }

    static func gauge(consumed: Int, budget: Int) -> LimitGauge {
        let percent = budget > 0 ? Int((Double(consumed) / Double(budget)) * 100) : 0
        let tomorrow = Calendar.current.date(
            byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())
        ) ?? Date()
        return LimitGauge(
            id: "codex_daily_tokens",
            kind: .codexDailyTokens,
            percent: percent,
            severity: severity(for: percent),
            resetsAt: tomorrow,
            isActive: true
        )
    }

    private static func severity(for percent: Int) -> Severity {
        switch percent {
        case ..<CodexGaugeThresholds.warning: .normal
        case ..<CodexGaugeThresholds.critical: .warning
        case ..<100: .critical
        default: .limited
        }
    }
}

/// Live client for OpenAI's Organization Usage API. Requires an Admin API
/// key (CodexAdminKeyStore) — Codex CLI's own ChatGPT-login OAuth session in
/// ~/.codex/auth.json cannot call this endpoint.
struct CodexUsageClient: UsageClient {
    private static let endpoint = URL(string: "https://api.openai.com/v1/organization/usage/completions")!

    func fetchUsage(token: String) async throws -> UsageSnapshot {
        var components = URLComponents(url: Self.endpoint, resolvingAgainstBaseURL: false)!
        let startOfToday = Calendar.current.startOfDay(for: Date())
        components.queryItems = [
            URLQueryItem(name: "start_time", value: String(Int(startOfToday.timeIntervalSince1970))),
            URLQueryItem(name: "bucket_width", value: "1d"),
        ]

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 401 else { throw UsageClientError.unauthorised }
        guard (200..<300).contains(status) else {
            throw UsageClientError.serverError(status: status)
        }
        return try CodexUsageDecoder.decode(
            data, budget: CodexBudgetSettings.currentDailyBudget(), fetchedAt: Date()
        )
    }
}
