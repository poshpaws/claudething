import Foundation

/// Read-only access to Claude Code's OAuth credentials. Returns nil when no
/// credentials exist — the app then runs in transcript-only mode.
protocol CredentialStore: Sendable {
    func credential() throws -> OAuthCredential?
}

/// Client for `GET /api/oauth/usage`.
protocol UsageClient: Sendable {
    func fetchUsage(token: String) async throws -> UsageSnapshot
}

/// Read-only access to Codex account limits and aggregate token activity.
protocol CodexUsageClient: Sendable {
    func fetchUsage() async throws -> UsageSnapshot
}

/// Read-only access to Kiro plan credit usage through the local ACP process.
protocol KiroUsageClient: Sendable {
    func fetchUsage() async throws -> UsageSnapshot
}

/// Transcript-derived spend estimates (task 3 — not yet implemented).
protocol TranscriptStoring: Sendable {
    var estimates: AsyncStream<SpendEstimate> { get }
    func start() async
}

/// Threshold notifications (task 7 — not yet implemented).
@MainActor
protocol Notifying {
    func evaluate(_ limits: [LimitGauge], thresholds: [Int])
}
