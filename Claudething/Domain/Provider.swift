import Foundation

/// The tracked coding-agent CLI. Each has its own credential source, usage
/// client, and transcript store — see AppContainer.
enum Provider: String, CaseIterable, Identifiable, Sendable {
    case claude
    case codex

    var id: String { rawValue }

    static let storageKey = "selectedProvider"

    var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }

    /// Company name shown in "actual, from …" captions and the billing link.
    var creditSourceLabel: String {
        switch self {
        case .claude: "Anthropic"
        case .codex: "OpenAI"
        }
    }

    var signInHint: String {
        switch self {
        case .claude: "Sign in via Claude Code to see limits."
        case .codex: "Add an OpenAI Admin API key in Settings to see usage."
        }
    }

    var reauthHint: String {
        switch self {
        case .claude: "Open Claude Code to re-authenticate."
        case .codex: "Check your OpenAI Admin API key in Settings."
        }
    }

    var billingURL: URL {
        switch self {
        case .claude: URL(string: "https://claude.ai/new#settings/usage")!
        case .codex: URL(string: "https://platform.openai.com/settings/organization/usage")!
        }
    }
}
