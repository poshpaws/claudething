import Foundation

/// Composition root: live Keychain + endpoint polling, live transcript store,
/// per provider.
@MainActor
enum AppContainer {
    static func makeUsageViewModel(for provider: Provider) -> UsageViewModel {
        switch provider {
        case .claude: makeClaudeUsageViewModel()
        case .codex: makeCodexUsageViewModel()
        }
    }

    private static func makeClaudeUsageViewModel() -> UsageViewModel {
        let viewModel = UsageViewModel(
            credentialStore: KeychainCredentialStore(),
            usageClient: LiveUsageClient(),
            notifier: LiveNotifier(),
            thresholds: { NotificationSettings.currentThresholds() }
        )
        viewModel.startPolling()
        viewModel.observe(makeClaudeTranscriptStore())
        return viewModel
    }

    private static func makeCodexUsageViewModel() -> UsageViewModel {
        let viewModel = UsageViewModel(
            credentialStore: CodexAdminKeyStore(),
            usageClient: CodexUsageClient(),
            notifier: LiveNotifier(),
            thresholds: { NotificationSettings.currentThresholds() }
        )
        viewModel.startPolling()
        viewModel.observe(makeCodexTranscriptStore())
        return viewModel
    }

    private static func makeClaudeTranscriptStore() -> TranscriptStore {
        let table = (try? PriceTable.bundled())
            ?? PriceTable(asOf: .distantPast, rates: [:])
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/projects")
        return TranscriptStore(root: root, pricing: PricingEngine(table: table))
    }

    private static func makeCodexTranscriptStore() -> CodexTranscriptStore {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions")
        return CodexTranscriptStore(root: root)
    }
}
