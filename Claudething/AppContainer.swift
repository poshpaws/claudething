import Foundation

/// Composition root: live Keychain + endpoint polling, live transcript store.
@MainActor
enum AppContainer {
    static func makeUsageViewModel() -> UsageViewModel {
        let viewModel = UsageViewModel(
            credentialStore: KeychainCredentialStore(),
            usageClient: LiveUsageClient(),
            notifier: LiveNotifier(),
            thresholds: { NotificationSettings.currentThresholds() }
        )
        viewModel.startPolling()
        viewModel.observe(makeTranscriptStore())
        return viewModel
    }

    private static func makeTranscriptStore() -> TranscriptStore {
        let table = (try? PriceTable.bundled())
            ?? PriceTable(asOf: .distantPast, rates: [:])
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/projects")
        return TranscriptStore(root: root, pricing: PricingEngine(table: table))
    }
}
