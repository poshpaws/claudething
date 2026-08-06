import Foundation
import Observation
import os

private let logger = Logger(subsystem: "com.swissunixsupport.claudething", category: "usage-polling")

/// Owns UsageState; merges endpoint snapshots and transcript estimates into it.
@MainActor
@Observable
final class UsageViewModel {
    private(set) var state = UsageState()

    private let credentialStore: CredentialStore
    private let usageClient: UsageClient
    private let notifier: Notifying
    private let thresholds: @MainActor () -> [Int]

    // @ObservationIgnored: not UI state, and required before nonisolated(unsafe)
    // has any effect — the @Observable macro's tracked-accessor wrapper is
    // what made the plain `nonisolated(unsafe)` a no-op.
    @ObservationIgnored private nonisolated(unsafe) var pollTask: Task<Void, Never>?
    @ObservationIgnored private nonisolated(unsafe) var estimateTask: Task<Void, Never>?
    private var consecutiveFailures = 0

    /// In-memory cache of the Keychain-read credential. Valid for as long as
    /// Anthropic says the access token is valid (`expiresAt`), so the
    /// Keychain — and its OS access-consent prompt — is only touched once per
    /// token lifetime, not once per poll or once per wake.
    @ObservationIgnored private var cachedCredential: OAuthCredential?

    /// Re-read this long before the token's real expiry, so a poll never
    /// races a token that expires mid-request.
    private static let expiryBuffer: TimeInterval = 60

    init(
        credentialStore: CredentialStore,
        usageClient: UsageClient,
        notifier: Notifying = NullNotifier(),
        thresholds: @escaping @MainActor () -> [Int] = { [75, 90] }
    ) {
        self.credentialStore = credentialStore
        self.usageClient = usageClient
        self.notifier = notifier
        self.thresholds = thresholds
    }

    deinit {
        pollTask?.cancel()
        estimateTask?.cancel()
    }

    /// Consume transcript-derived estimates for the app's lifetime.
    func observe(_ store: any TranscriptStoring) {
        estimateTask?.cancel()
        estimateTask = Task {
            await store.start()
            for await estimate in store.estimates {
                apply(estimate: estimate)
            }
        }
    }

    /// Poll the usage endpoint until cancelled, backing off on failure.
    func startPolling() {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                await refresh()
                let interval = PollInterval.seconds(afterFailures: consecutiveFailures)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    /// Single fetch: read token, hit the usage endpoint, merge the snapshot.
    /// On 401 the Keychain is re-read once (Claude Code refreshes the token
    /// itself); a second 401 means the user must re-auth via Claude Code.
    func refresh() async {
        guard let token = currentToken() else {
            state.mode = .transcriptOnly
            return
        }
        await fetch(token: token, onUnauthorised: .retryWithFreshToken)
    }

    /// Cached token if it's still valid; otherwise reads the Keychain once
    /// and caches the result for the remainder of its real Anthropic-issued
    /// lifetime.
    private func currentToken() -> String? {
        if let cachedCredential, cachedCredential.expiresAt > Date().addingTimeInterval(Self.expiryBuffer) {
            logger.debug("Cache hit, expires \(cachedCredential.expiresAt.description, privacy: .public)")
            return cachedCredential.accessToken
        }
        logger.info("Cache miss or expired, reading Keychain")
        guard let credential = try? credentialStore.credential() else { return nil }
        cachedCredential = credential
        return credential.accessToken
    }

    /// Merge a transcript-derived estimate. Called by the TranscriptStore
    /// stream consumer; wired to preview data in SwiftUI previews.
    func apply(estimate: SpendEstimate) {
        state.estimate = estimate
    }

    private enum UnauthorisedPolicy {
        case retryWithFreshToken
        case requireReauth
    }

    private func fetch(token: String, onUnauthorised policy: UnauthorisedPolicy) async {
        do {
            apply(try await usageClient.fetchUsage(token: token))
        } catch UsageClientError.unauthorised {
            await handleUnauthorised(policy)
        } catch {
            state.mode = .stale
            consecutiveFailures += 1
        }
    }

    private func handleUnauthorised(_ policy: UnauthorisedPolicy) async {
        logger.warning("Got 401, policy=\(String(describing: policy), privacy: .public)")
        guard policy == .retryWithFreshToken,
              let fresh = try? credentialStore.credential()
        else {
            logger.error("Second 401 or Keychain read failed — requiring reauth")
            cachedCredential = nil
            state.mode = .reauthRequired
            return
        }
        cachedCredential = fresh
        await fetch(token: fresh.accessToken, onUnauthorised: .requireReauth)
    }

    private func apply(_ snapshot: UsageSnapshot) {
        state.limits = snapshot.limits
        state.creditSpend = snapshot.creditSpend
        state.lastUpdated = snapshot.fetchedAt
        state.mode = .live
        consecutiveFailures = 0
        notifier.evaluate(snapshot.limits, thresholds: thresholds())
    }
}

/// No-op notifier for previews and tests that don't care about notifications.
@MainActor
struct NullNotifier: Notifying {
    func evaluate(_ limits: [LimitGauge], thresholds: [Int]) {}
}
