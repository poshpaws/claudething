import Foundation
import Observation
import os

private let logger = Logger(subsystem: "com.swissunixsupport.claudething", category: "usage-polling")

/// Owns UsageState and switches between Claude and Codex read-only sources.
@MainActor
@Observable
final class UsageViewModel {
    private(set) var state = UsageState()
    private(set) var provider: UsageProvider

    private let credentialStore: CredentialStore
    private let usageClient: UsageClient
    private let codexUsageClient: CodexUsageClient
    private let kiroUsageClient: KiroUsageClient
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
        codexUsageClient: CodexUsageClient = UnavailableCodexUsageClient(),
        kiroUsageClient: KiroUsageClient = UnavailableKiroUsageClient(),
        notifier: Notifying = NullNotifier(),
        thresholds: @escaping @MainActor () -> [Int] = { [75, 90] },
        initialProvider: UsageProvider = .claude
    ) {
        self.credentialStore = credentialStore
        self.usageClient = usageClient
        self.codexUsageClient = codexUsageClient
        self.kiroUsageClient = kiroUsageClient
        self.notifier = notifier
        self.thresholds = thresholds
        provider = initialProvider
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

    func selectProvider(_ provider: UsageProvider) {
        guard provider != self.provider else { return }
        self.provider = provider
        UsageProviderSettings.save(provider)
        state = UsageState(mode: .loading, estimate: state.estimate)
        consecutiveFailures = 0
        Task { await refresh() }
    }

    /// Single fetch from the selected provider.
    func refresh() async {
        let requestedProvider = provider
        switch requestedProvider {
        case .claude:
            await refreshClaude(expectedProvider: requestedProvider)
        case .codex:
            await refreshCodex(expectedProvider: requestedProvider)
        case .kiro:
            await refreshKiro(expectedProvider: requestedProvider)
        }
    }

    /// Read the Claude token, hit the usage endpoint, and merge the snapshot.
    /// On 401 the Keychain is re-read once; a second 401 requires re-auth.
    private func refreshClaude(expectedProvider: UsageProvider) async {
        guard let token = currentToken() else {
            if provider == expectedProvider { state.mode = .transcriptOnly }
            return
        }
        await fetchClaude(
            token: token,
            onUnauthorised: .retryWithFreshToken,
            expectedProvider: expectedProvider
        )
    }

    private func refreshCodex(expectedProvider: UsageProvider) async {
        await refreshExternal(
            expectedProvider: expectedProvider,
            fetch: codexUsageClient.fetchUsage,
            typedMessage: { ($0 as? CodexUsageClientError)?.localizedDescription }
        )
    }

    private func refreshKiro(expectedProvider: UsageProvider) async {
        await refreshExternal(
            expectedProvider: expectedProvider,
            fetch: kiroUsageClient.fetchUsage,
            typedMessage: { ($0 as? KiroUsageClientError)?.localizedDescription }
        )
    }

    /// Shared fetch-and-apply logic for external provider clients (Codex, Kiro).
    private func refreshExternal(
        expectedProvider: UsageProvider,
        fetch: () async throws -> UsageSnapshot,
        typedMessage: (Error) -> String?
    ) async {
        do {
            let snapshot = try await fetch()
            guard provider == expectedProvider else { return }
            apply(snapshot)
        } catch {
            guard provider == expectedProvider else { return }
            if let message = typedMessage(error) {
                state.mode = .unavailable(message)
            } else {
                state.mode = .stale
            }
            consecutiveFailures += 1
        }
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

    private func fetchClaude(
        token: String,
        onUnauthorised policy: UnauthorisedPolicy,
        expectedProvider: UsageProvider
    ) async {
        do {
            let snapshot = try await usageClient.fetchUsage(token: token)
            guard provider == expectedProvider else { return }
            apply(snapshot)
        } catch UsageClientError.unauthorised {
            await handleUnauthorised(policy, expectedProvider: expectedProvider)
        } catch {
            guard provider == expectedProvider else { return }
            state.mode = .stale
            consecutiveFailures += 1
        }
    }

    private func handleUnauthorised(
        _ policy: UnauthorisedPolicy,
        expectedProvider: UsageProvider
    ) async {
        guard provider == expectedProvider else { return }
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
        await fetchClaude(
            token: fresh.accessToken,
            onUnauthorised: .requireReauth,
            expectedProvider: expectedProvider
        )
    }

    private func apply(_ snapshot: UsageSnapshot) {
        let localThresholds = thresholds()
        state.limits = snapshot.limits.map { gauge in
            var gauge = gauge
            gauge.severity = max(
                gauge.severity,
                Severity.forUsage(gauge.percent, thresholds: localThresholds)
            )
            return gauge
        }
        state.creditSpend = snapshot.creditSpend
        state.tokenActivity = snapshot.tokenActivity
        state.creditUsage = snapshot.creditUsage
        state.lastUpdated = snapshot.fetchedAt
        state.mode = .live
        consecutiveFailures = 0
        notifier.evaluate(state.limits, thresholds: localThresholds)
    }
}

/// No-op notifier for previews and tests that don't care about notifications.
@MainActor
struct NullNotifier: Notifying {
    func evaluate(_ limits: [LimitGauge], thresholds: [Int]) {}
}
