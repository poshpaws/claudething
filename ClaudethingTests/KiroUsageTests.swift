import Foundation
import Testing

@testable import claudething

private let kiroUsageFixture = """
{
  "success": true,
  "message": "Plan: KIRO PRO | 1 usage breakdowns",
  "data": {
    "planName": "KIRO PRO",
    "billingCycleReset": "2026-09-01",
    "overagesEnabled": false,
    "isEnterprise": true,
    "usageBreakdowns": [
      {
        "resourceType": "CREDIT",
        "displayName": "Credits",
        "used": 273.62,
        "limit": 1000,
        "percentage": 27,
        "currentOverages": 0,
        "overageRate": 0.04,
        "overageCharges": 0,
        "currency": "USD",
        "hasLimit": true
      }
    ],
    "bonusCredits": [],
    "addOnCredits": [],
    "overageCapable": true
  }
}
"""

struct KiroUsageSnapshotDecoderTests {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    @Test func credit_breakdown_becomes_monthly_gauge_and_plan_summary() throws {
        let response = try JSONDecoder().decode(
            KiroACPUsageResponse.self,
            from: Data(kiroUsageFixture.utf8)
        )
        let fetchedAt = Date(timeIntervalSince1970: 1_786_020_000)

        let snapshot = try KiroUsageSnapshotDecoder.snapshot(
            response,
            fetchedAt: fetchedAt,
            calendar: utcCalendar
        )

        #expect(snapshot.limits.count == 1)
        #expect(snapshot.limits[0].id == "kiro-monthly-credits")
        #expect(snapshot.limits[0].displayTitle == "Credits")
        #expect(snapshot.limits[0].percent == 27)
        #expect(snapshot.limits[0].isActive)
        #expect(snapshot.creditUsage?.used == Decimal(string: "273.62"))
        #expect(snapshot.creditUsage?.limit == 1000)
        #expect(snapshot.creditUsage?.remainingPercent == 73)
        #expect(snapshot.creditUsage?.planName == "KIRO PRO")
    }

    @Test func fractional_percentage_is_rounded_to_gauge_percent() throws {
        let fixture = kiroUsageFixture.replacingOccurrences(
            of: "\"percentage\": 27,",
            with: "\"percentage\": 40.396,"
        )
        let response = try JSONDecoder().decode(
            KiroACPUsageResponse.self,
            from: Data(fixture.utf8)
        )

        let snapshot = try KiroUsageSnapshotDecoder.snapshot(
            response,
            fetchedAt: Date(timeIntervalSince1970: 1_786_020_000),
            calendar: utcCalendar
        )

        #expect(snapshot.limits[0].percent == 40)
        #expect(snapshot.creditUsage?.remainingPercent == 60)
    }

    @Test func missing_credit_breakdown_is_rejected() throws {
        let response = KiroACPUsageResponse(
            success: true,
            message: nil,
            data: .init(
                planName: "KIRO PRO",
                billingCycleReset: "2026-09-01",
                usageBreakdowns: []
            )
        )

        #expect(throws: KiroUsageClientError.invalidResponse) {
            try KiroUsageSnapshotDecoder.snapshot(response, fetchedAt: .now)
        }
    }
}

struct KiroExecutableLocatorTests {
    @Test func explicit_binary_override_takes_priority() throws {
        let binary = URL(fileURLWithPath: "/bin/sh")
        let result = KiroExecutableLocator.find(
            environment: ["KIRO_CLI_BIN": binary.path, "PATH": ""],
            home: URL(fileURLWithPath: "/private/tmp")
        )

        #expect(result == binary)
    }
}

private struct KiroNoCredentialStore: CredentialStore {
    func credential() throws -> OAuthCredential? { nil }
}

private final class KiroUnusedClaudeClient: UsageClient, @unchecked Sendable {
    private(set) var fetchCount = 0

    func fetchUsage(token: String) async throws -> UsageSnapshot {
        fetchCount += 1
        return UsageSnapshot(limits: [], creditSpend: nil, fetchedAt: .now)
    }
}

private final class KiroFakeClient: KiroUsageClient, @unchecked Sendable {
    var result: Result<UsageSnapshot, any Error>
    private(set) var fetchCount = 0

    init(result: Result<UsageSnapshot, any Error>) { self.result = result }

    func fetchUsage() async throws -> UsageSnapshot {
        fetchCount += 1
        return try result.get()
    }
}

@MainActor
struct KiroUsageViewModelTests {
    @Test func kiro_provider_uses_kiro_client_and_applies_credits() async {
        let claude = KiroUnusedClaudeClient()
        let credits = CreditUsage(
            used: 25,
            limit: 100,
            remainingPercent: 75,
            resetsAt: Date(timeIntervalSince1970: 100),
            planName: "KIRO PRO"
        )
        let snapshot = UsageSnapshot(
            limits: [],
            creditSpend: nil,
            fetchedAt: Date(timeIntervalSince1970: 10),
            creditUsage: credits
        )
        let kiro = KiroFakeClient(result: .success(snapshot))
        let sut = UsageViewModel(
            credentialStore: KiroNoCredentialStore(),
            usageClient: claude,
            kiroUsageClient: kiro,
            initialProvider: .kiro
        )

        await sut.refresh()

        #expect(sut.state.mode == .live)
        #expect(sut.state.creditUsage == credits)
        #expect(kiro.fetchCount == 1)
        #expect(claude.fetchCount == 0)
    }

    @Test func missing_kiro_cli_surfaces_an_actionable_message() async {
        let sut = UsageViewModel(
            credentialStore: KiroNoCredentialStore(),
            usageClient: KiroUnusedClaudeClient(),
            kiroUsageClient: KiroFakeClient(result: .failure(KiroUsageClientError.notInstalled)),
            initialProvider: .kiro
        )

        await sut.refresh()

        #expect(sut.state.mode == .unavailable("Install the Kiro CLI to see Kiro usage."))
    }
}
