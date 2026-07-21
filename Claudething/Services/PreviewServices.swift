import Foundation

/// Static preview/fake implementations used until the live services land
/// (Keychain: task 5, transcripts: task 3). Data mirrors the endpoint spike.
struct PreviewCredentialStore: CredentialStore {
    func accessToken() throws -> String? { "preview-token" }
}

struct PreviewUsageClient: UsageClient {
    func fetchUsage(token: String) async throws -> UsageSnapshot {
        let now = Date()
        return UsageSnapshot(
            limits: [
                LimitGauge(
                    id: "session", kind: .session, percent: 66, severity: .normal,
                    resetsAt: now.addingTimeInterval(2 * 3600 + 8 * 60), isActive: true
                ),
                LimitGauge(
                    id: "weekly_all", kind: .weeklyAll, percent: 31, severity: .normal,
                    resetsAt: now.addingTimeInterval(3 * 86400 + 19 * 3600), isActive: false
                ),
            ],
            creditSpend: Money(amountMinor: 3242, exponent: 2, currencyCode: "GBP"),
            fetchedAt: now
        )
    }
}

enum PreviewData {
    static let estimate = SpendEstimate(
        todayCost: 4.87,
        last7DaysCost: 31.20,
        perModel: [
            ModelUsage(
                modelID: "claude-fable-5", displayName: "Fable 5",
                inputTokens: 1_900_000, outputTokens: 84_000, estimatedCost: 3.61
            ),
            ModelUsage(
                modelID: "claude-sonnet-5", displayName: "Sonnet 5",
                inputTokens: 1_100_000, outputTokens: 52_000, estimatedCost: 1.05
            ),
            ModelUsage(
                modelID: "claude-haiku-4-5", displayName: "Haiku 4.5",
                inputTokens: 600_000, outputTokens: 18_000, estimatedCost: 0.21
            ),
        ],
        dailyCosts: [:],
        priceTableDate: Date(timeIntervalSince1970: 1_782_864_000)
    )
}
