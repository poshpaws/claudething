import Foundation
import Testing

@testable import claudething

private let codexBusinessRateLimits = """
{
  "rateLimits": {
    "limitId": "codex",
    "primary": null,
    "secondary": null,
    "individualLimit": {
      "limit": "3000",
      "used": "52.8679",
      "remainingPercent": 98,
      "resetsAt": 1788220800
    },
    "rateLimitReachedType": null
  },
  "rateLimitsByLimitId": null
}
"""

private let codexWindowRateLimits = """
{
  "rateLimits": {
    "limitId": "codex",
    "primary": {"usedPercent": 25, "windowDurationMins": 300, "resetsAt": 1786020000},
    "secondary": {"usedPercent": 18, "windowDurationMins": 10080, "resetsAt": 1786420000},
    "individualLimit": null,
    "rateLimitReachedType": null
  }
}
"""

private let codexTokenActivity = """
{
  "summary": {
    "lifetimeTokens": 3518288,
    "peakDailyTokens": 3465829,
    "currentStreakDays": 1
  },
  "dailyUsageBuckets": [
    {"startDate": "2026-08-05", "tokens": 1000},
    {"startDate": "2026-08-06", "tokens": 52459}
  ]
}
"""

struct CodexUsageSnapshotDecoderTests {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    @Test func monthly_credit_limit_becomes_a_gauge_and_credit_summary() throws {
        let rates = try JSONDecoder().decode(
            CodexRateLimitsResponse.self,
            from: Data(codexBusinessRateLimits.utf8)
        )
        let activity = try JSONDecoder().decode(
            CodexTokenUsageResponse.self,
            from: Data(codexTokenActivity.utf8)
        )
        let fetchedAt = utcCalendar.date(from: DateComponents(
            year: 2026, month: 8, day: 6, hour: 12
        ))!

        let snapshot = CodexUsageSnapshotDecoder.snapshot(
            rateLimits: rates,
            activity: activity,
            fetchedAt: fetchedAt,
            calendar: utcCalendar
        )

        #expect(snapshot.limits.count == 1)
        #expect(snapshot.limits[0].displayTitle == "Monthly credits")
        #expect(snapshot.limits[0].percent == 2)
        #expect(snapshot.limits[0].isActive)
        #expect(snapshot.creditUsage?.used == Decimal(string: "52.8679"))
        #expect(snapshot.creditUsage?.limit == 3000)
        #expect(snapshot.tokenActivity?.todayTokens == 52_459)
        #expect(snapshot.tokenActivity?.lifetimeTokens == 3_518_288)
    }

    @Test func codex_windows_are_named_by_duration() throws {
        let rates = try JSONDecoder().decode(
            CodexRateLimitsResponse.self,
            from: Data(codexWindowRateLimits.utf8)
        )
        let activity = try JSONDecoder().decode(
            CodexTokenUsageResponse.self,
            from: Data(codexTokenActivity.utf8)
        )

        let snapshot = CodexUsageSnapshotDecoder.snapshot(
            rateLimits: rates,
            activity: activity,
            fetchedAt: Date(timeIntervalSince1970: 1_786_020_000),
            calendar: utcCalendar
        )

        #expect(snapshot.limits.map(\.displayTitle) == ["Session (5 h)", "Weekly"])
        let activeLimitCount = snapshot.limits.filter { $0.isActive }.count
        #expect(activeLimitCount == snapshot.limits.count)
        #expect(snapshot.limits.map(\.percent) == [25, 18])
    }
}

private struct NoCredentialStore: CredentialStore {
    func credential() throws -> OAuthCredential? { nil }
}

private final class UnusedClaudeClient: UsageClient, @unchecked Sendable {
    private(set) var fetchCount = 0

    func fetchUsage(token: String) async throws -> UsageSnapshot {
        fetchCount += 1
        return UsageSnapshot(limits: [], creditSpend: nil, fetchedAt: .now)
    }
}

private final class FakeCodexClient: CodexUsageClient, @unchecked Sendable {
    var result: Result<UsageSnapshot, any Error>
    private(set) var fetchCount = 0

    init(result: Result<UsageSnapshot, any Error>) { self.result = result }

    func fetchUsage() async throws -> UsageSnapshot {
        fetchCount += 1
        return try result.get()
    }
}

@MainActor
struct CodexUsageViewModelTests {
    @Test func codex_provider_uses_codex_client_and_applies_activity() async {
        let claude = UnusedClaudeClient()
        let activity = TokenActivity(
            todayTokens: 42,
            lifetimeTokens: 100,
            peakDailyTokens: 50,
            currentStreakDays: 2,
            dailyTokens: []
        )
        let snapshot = UsageSnapshot(
            limits: [],
            creditSpend: nil,
            fetchedAt: Date(timeIntervalSince1970: 10),
            tokenActivity: activity
        )
        let codex = FakeCodexClient(result: .success(snapshot))
        let sut = UsageViewModel(
            credentialStore: NoCredentialStore(),
            usageClient: claude,
            codexUsageClient: codex,
            initialProvider: .codex
        )

        await sut.refresh()

        #expect(sut.state.mode == .live)
        #expect(sut.state.tokenActivity == activity)
        #expect(codex.fetchCount == 1)
        #expect(claude.fetchCount == 0)
    }

    @Test func missing_codex_cli_surfaces_an_actionable_message() async {
        let sut = UsageViewModel(
            credentialStore: NoCredentialStore(),
            usageClient: UnusedClaudeClient(),
            codexUsageClient: FakeCodexClient(result: .failure(CodexUsageClientError.notInstalled)),
            initialProvider: .codex
        )

        await sut.refresh()

        #expect(sut.state.mode == .unavailable("Install the Codex CLI to see Codex usage."))
    }
}
