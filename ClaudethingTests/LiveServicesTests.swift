import Foundation
import Testing

@testable import claudething

// MARK: - Fixtures

private let spikeResponse = """
{
  "five_hour": {"utilization": 66.0, "resets_at": "2026-07-21T16:50:00.002468+00:00"},
  "seven_day": {"utilization": 31.0, "resets_at": "2026-07-25T10:00:00.002491+00:00"},
  "seven_day_opus": null,
  "tangelo": null,
  "iguana_necktie": null,
  "limits": [
    {"kind": "session", "group": "session", "percent": 66, "severity": "normal",
     "resets_at": "2026-07-21T16:50:00.002468+00:00", "scope": null, "is_active": true},
    {"kind": "weekly_all", "group": "weekly", "percent": 31, "severity": "normal",
     "resets_at": "2026-07-25T10:00:00.002491+00:00", "scope": null, "is_active": false}
  ],
  "extra_usage": {"is_enabled": true, "used_credits": 3242.0, "currency": "GBP"},
  "spend": {"used": {"amount_minor": 3242, "currency": "GBP", "exponent": 2},
            "limit": null, "percent": 0, "severity": "normal", "enabled": true},
  "member_dashboard_available": false
}
"""

private let tolerantResponse = """
{
  "limits": [
    {"kind": "banana_bread", "percent": 12, "resets_at": "2026-07-21T16:50:00+00:00",
     "is_active": true, "brand_new_field": {"nested": true}},
    {"kind": "session", "percent": 5}
  ],
  "spend": {"used": null},
  "never_seen_before": [1, 2, 3]
}
"""

// MARK: - Credential parsing

struct OAuthCredentialsTests {
    @Test func parse_valid_keychain_json_yields_access_token() throws {
        let json = #"{"claudeAiOauth": {"accessToken": "tok-123", "refreshToken": "r", "expiresAt": 1000}}"#
        let credential = try OAuthCredentials.parse(Data(json.utf8))
        #expect(credential?.accessToken == "tok-123")
        #expect(credential?.expiresAt == Date(timeIntervalSince1970: 1))
    }

    @Test func parse_missing_oauth_object_yields_nil() throws {
        let json = #"{"somethingElse": {}}"#
        #expect(try OAuthCredentials.parse(Data(json.utf8)) == nil)
    }
}

// MARK: - Endpoint decoding

struct UsageSnapshotDecoderTests {
    @Test func spike_response_decodes_limits_and_spend() throws {
        let iso = ISO8601DateFormatter()
        let snapshot = try UsageSnapshotDecoder.decode(
            Data(spikeResponse.utf8), fetchedAt: Date(timeIntervalSince1970: 0)
        )

        #expect(snapshot.limits.count == 2)
        let session = try #require(snapshot.limits.first)
        #expect(session.kind == .session)
        #expect(session.percent == 66)
        #expect(session.severity == .normal)
        #expect(session.isActive)
        let expected = try #require(iso.date(from: "2026-07-21T16:50:00+00:00"))
        #expect(abs(session.resetsAt.timeIntervalSince(expected)) < 1)

        #expect(snapshot.creditSpend == Money(amountMinor: 3242, exponent: 2, currencyCode: "GBP"))
        #expect(snapshot.fetchedAt == Date(timeIntervalSince1970: 0))
    }

    @Test func unknown_kinds_and_fields_are_tolerated_incomplete_limits_skipped() throws {
        let snapshot = try UsageSnapshotDecoder.decode(Data(tolerantResponse.utf8), fetchedAt: .now)

        #expect(snapshot.limits.count == 1)
        let gauge = try #require(snapshot.limits.first)
        #expect(gauge.kind == .unknown)
        #expect(gauge.id == "banana_bread")
        #expect(gauge.severity == .normal)
        #expect(snapshot.creditSpend == nil)
    }

    @Test func malformed_json_throws() {
        #expect(throws: (any Error).self) {
            try UsageSnapshotDecoder.decode(Data("not json".utf8), fetchedAt: .now)
        }
    }

    @Test func empty_object_yields_empty_snapshot() throws {
        let snapshot = try UsageSnapshotDecoder.decode(Data("{}".utf8), fetchedAt: .now)
        #expect(snapshot.limits.isEmpty)
        #expect(snapshot.creditSpend == nil)
    }
}

// MARK: - Backoff

struct PollIntervalTests {
    @Test(arguments: [
        (0, 60.0), (1, 120.0), (2, 240.0), (3, 480.0), (4, 900.0), (10, 900.0),
    ])
    func backoff_doubles_from_base_and_caps(failures: Int, expected: Double) {
        #expect(PollInterval.seconds(afterFailures: failures) == expected)
    }
}

// MARK: - 401 handling

private final class SequenceCredentialStore: CredentialStore, @unchecked Sendable {
    private var tokens: [String?]
    init(tokens: [String?]) { self.tokens = tokens }
    func credential() throws -> OAuthCredential? {
        guard !tokens.isEmpty, let token = tokens.removeFirst() else { return nil }
        return OAuthCredential(accessToken: token, expiresAt: .distantFuture)
    }
}

private final class SequencedUsageClient: UsageClient, @unchecked Sendable {
    private var results: [Result<UsageSnapshot, Error>]
    private(set) var seenTokens: [String] = []

    init(results: [Result<UsageSnapshot, Error>]) { self.results = results }

    func fetchUsage(token: String) async throws -> UsageSnapshot {
        seenTokens.append(token)
        return try results.removeFirst().get()
    }
}

@MainActor
struct UsageViewModelReauthTests {
    private static let snapshot = UsageSnapshot(
        limits: [], creditSpend: nil, fetchedAt: Date(timeIntervalSince1970: 1)
    )

    @Test func unauthorised_once_rereads_keychain_and_recovers() async {
        let client = SequencedUsageClient(results: [
            .failure(UsageClientError.unauthorised), .success(Self.snapshot),
        ])
        let sut = UsageViewModel(
            credentialStore: SequenceCredentialStore(tokens: ["old", "fresh"]),
            usageClient: client
        )

        await sut.refresh()

        #expect(sut.state.mode == .live)
        #expect(client.seenTokens == ["old", "fresh"])
    }

    @Test func unauthorised_twice_requires_reauth() async {
        let client = SequencedUsageClient(results: [
            .failure(UsageClientError.unauthorised), .failure(UsageClientError.unauthorised),
        ])
        let sut = UsageViewModel(
            credentialStore: SequenceCredentialStore(tokens: ["old", "fresh"]),
            usageClient: client
        )

        await sut.refresh()

        #expect(sut.state.mode == .reauthRequired)
    }
}
