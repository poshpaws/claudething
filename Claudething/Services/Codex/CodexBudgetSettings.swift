import Foundation

/// UserDefaults-backed daily token budget for the Codex gauge. OpenAI's
/// usage endpoint reports raw consumption, not a plan-tied limit, so
/// "percent remaining" is computed against this user-defined number —
/// mirrors NotificationSettings' pattern (readable outside SwiftUI, editable
/// from SettingsView via @AppStorage on the same key).
enum CodexBudgetSettingsKeys {
    static let dailyTokenBudget = "codexDailyTokenBudget"
}

enum CodexBudgetSettings {
    static let defaultDailyBudget = 1_000_000

    static func currentDailyBudget() -> Int {
        let stored = UserDefaults.standard.object(forKey: CodexBudgetSettingsKeys.dailyTokenBudget) as? Int
        return stored ?? defaultDailyBudget
    }
}
