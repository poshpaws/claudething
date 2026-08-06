import Foundation
import Testing

@testable import claudething

private func gauge(
    kind: LimitGauge.Kind = .session,
    percent: Int = 66,
    severity: Severity = .normal,
    isActive: Bool = true
) -> LimitGauge {
    LimitGauge(
        id: kind.rawValue,
        kind: kind,
        percent: percent,
        severity: severity,
        resetsAt: Date(timeIntervalSince1970: 1_800_000_000),
        isActive: isActive
    )
}

struct UsageStateTests {
    @Test func worst_active_severity_ignores_inactive_limits() {
        var state = UsageState()
        state.limits = [
            gauge(kind: .session, severity: .warning, isActive: true),
            gauge(kind: .weeklyAll, severity: .critical, isActive: false),
        ]
        #expect(state.worstActiveSeverity == .warning)
    }

    @Test func worst_active_severity_defaults_to_normal_when_no_limits() {
        #expect(UsageState().worstActiveSeverity == .normal)
    }

    @Test func active_percent_comes_from_active_limit() {
        var state = UsageState()
        state.limits = [
            gauge(kind: .session, percent: 66, isActive: true),
            gauge(kind: .weeklyAll, percent: 31, isActive: false),
        ]
        #expect(state.activePercent == 66)
    }
}

@MainActor
private final class FakeNotifier: Notifying {
    private(set) var calls: [(limits: [LimitGauge], thresholds: [Int])] = []
    func evaluate(_ limits: [LimitGauge], thresholds: [Int]) {
        calls.append((limits, thresholds))
    }
}

private struct FakeCredentialStore: CredentialStore {
    var token: String?
    func credential() throws -> OAuthCredential? {
        token.map { OAuthCredential(accessToken: $0, expiresAt: .distantFuture) }
    }
}

private final class FakeUsageClient: UsageClient, @unchecked Sendable {
    let snapshot: UsageSnapshot
    private(set) var fetchCount = 0

    init(snapshot: UsageSnapshot) { self.snapshot = snapshot }

    func fetchUsage(token: String) async throws -> UsageSnapshot {
        fetchCount += 1
        return snapshot
    }
}

@MainActor
struct UsageViewModelTests {
    private static let snapshot = UsageSnapshot(
        limits: [gauge(severity: .warning)],
        creditSpend: Money(amountMinor: 3242, exponent: 2, currencyCode: "GBP"),
        fetchedAt: Date(timeIntervalSince1970: 1_752_000_000)
    )

    @Test func refresh_with_credentials_merges_snapshot_and_goes_live() async {
        let client = FakeUsageClient(snapshot: Self.snapshot)
        let sut = UsageViewModel(
            credentialStore: FakeCredentialStore(token: "tok"),
            usageClient: client
        )

        await sut.refresh()

        #expect(sut.state.limits == Self.snapshot.limits)
        #expect(sut.state.creditSpend == Self.snapshot.creditSpend)
        #expect(sut.state.lastUpdated == Self.snapshot.fetchedAt)
        #expect(sut.state.mode == .live)
        #expect(client.fetchCount == 1)
    }

    @Test func refresh_evaluates_notification_thresholds_against_new_limits() async {
        let notifier = FakeNotifier()
        let sut = UsageViewModel(
            credentialStore: FakeCredentialStore(token: "tok"),
            usageClient: FakeUsageClient(snapshot: Self.snapshot),
            notifier: notifier,
            thresholds: { [80, 95] }
        )

        await sut.refresh()

        #expect(notifier.calls.count == 1)
        #expect(notifier.calls[0].limits == Self.snapshot.limits)
        #expect(notifier.calls[0].thresholds == [80, 95])
    }

    @Test func apply_estimate_updates_state_without_touching_limits() async {
        let sut = UsageViewModel(
            credentialStore: FakeCredentialStore(token: "tok"),
            usageClient: FakeUsageClient(snapshot: Self.snapshot)
        )
        await sut.refresh()

        let estimate = SpendEstimate(
            todayCost: 4.87, last7DaysCost: 31.20, perModel: [],
            dailyCosts: [:], priceTableDate: Date(timeIntervalSince1970: 0)
        )
        sut.apply(estimate: estimate)

        #expect(sut.state.estimate == estimate)
        #expect(sut.state.limits == Self.snapshot.limits)
    }

    @Test func refresh_without_credentials_enters_transcript_only_without_fetching() async {
        let client = FakeUsageClient(snapshot: Self.snapshot)
        let sut = UsageViewModel(
            credentialStore: FakeCredentialStore(token: nil),
            usageClient: client
        )

        await sut.refresh()

        #expect(sut.state.mode == .transcriptOnly)
        #expect(sut.state.limits.isEmpty)
        #expect(client.fetchCount == 0)
    }
}
