import Foundation

/// Composition root. Limits come from the live Keychain + endpoint client;
/// spend estimates stay on preview data until the transcript store lands
/// (task 3).
@MainActor
enum AppContainer {
    static func makeUsageViewModel() -> UsageViewModel {
        let viewModel = UsageViewModel(
            credentialStore: KeychainCredentialStore(),
            usageClient: LiveUsageClient()
        )
        viewModel.startPolling()
        return viewModel
    }
}
