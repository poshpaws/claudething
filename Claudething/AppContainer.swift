import Foundation

/// Composition root for Claude, Codex, and Kiro read-only usage sources.
@MainActor
enum AppContainer {
    static func makeUsageViewModel() -> UsageViewModel {
        let viewModel = UsageViewModel(
            credentialStore: KeychainCredentialStore(),
            usageClient: LiveUsageClient(),
            codexUsageClient: LiveCodexUsageClient(),
            kiroUsageClient: LiveKiroUsageClient(),
            notifier: LiveNotifier(),
            thresholds: { NotificationSettings.currentThresholds() },
            initialProvider: UsageProviderSettings.current
        )
        viewModel.startPolling()
        viewModel.observe(makeTranscriptStore())
        return viewModel
    }

    static func makeUpdateChecker() -> UpdateChecker {
        let checker = UpdateChecker()
        checker.startPolling()
        return checker
    }

    private static func makeTranscriptStore() -> TranscriptStore {
        let table = (try? PriceTable.bundled())
            ?? PriceTable(asOf: .distantPast, rates: [:])
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/projects")
        return TranscriptStore(root: root, pricing: PricingEngine(table: table))
    }
}
