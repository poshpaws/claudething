import Foundation

/// Decoded result of `GET /api/oauth/usage` — the fields we use, nothing more.
struct UsageSnapshot: Equatable {
    var limits: [LimitGauge]
    var creditSpend: Money?
    var fetchedAt: Date
}

/// One entry of the endpoint's `limits[]` array.
struct LimitGauge: Equatable, Identifiable {
    enum Kind: String {
        case session
        case weeklyAll = "weekly_all"
        case weeklyOpus = "weekly_opus"
        case codexDailyTokens = "codex_daily_tokens"
        case unknown

        init(raw: String) {
            self = Kind(rawValue: raw) ?? .unknown
        }
    }

    var id: String
    var kind: Kind
    var percent: Int
    var severity: Severity
    var resetsAt: Date
    var isActive: Bool
}

extension LimitGauge {
    var displayTitle: String {
        switch kind {
        case .session: "Session (5 h)"
        case .weeklyAll: "Weekly — all models"
        case .weeklyOpus: "Weekly — Opus"
        case .codexDailyTokens: "Codex — daily tokens"
        case .unknown: id
        }
    }
}

/// Monetary amount in minor units, as delivered by `spend.used`.
struct Money: Equatable {
    var amountMinor: Int
    var exponent: Int
    var currencyCode: String

    func formatted(locale: Locale = .current) -> String {
        let divisor = pow(Decimal(10), exponent)
        let amount = Decimal(amountMinor) / divisor
        return amount.formatted(.currency(code: currencyCode).locale(locale))
    }
}
