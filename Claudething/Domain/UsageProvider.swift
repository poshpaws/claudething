import Foundation

enum UsageProvider: String, CaseIterable, Identifiable, Equatable {
    case claude
    case codex
    case kiro

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .kiro: "Kiro"
        }
    }

    var systemImage: String {
        switch self {
        case .claude: "pawprint"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .kiro: "k.circle"
        }
    }
}

enum UsageProviderSettings {
    static let key = "selectedUsageProvider"

    static var current: UsageProvider {
        guard let raw = UserDefaults.standard.string(forKey: key) else { return .claude }
        return UsageProvider(rawValue: raw) ?? .claude
    }

    static func save(_ provider: UsageProvider) {
        UserDefaults.standard.set(provider.rawValue, forKey: key)
    }
}
