import Foundation

/// Decoded result of `GET /api/oauth/usage` — the fields we use, nothing more.
struct UsageSnapshot: Equatable {
    var limits: [LimitGauge]
    var creditSpend: Money?
    var fetchedAt: Date
    var tokenActivity: TokenActivity? = nil
    var creditUsage: CreditUsage? = nil
}

/// One entry of the endpoint's `limits[]` array.
struct LimitGauge: Equatable, Identifiable {
    enum Kind: String {
        case session
        case weeklyAll = "weekly_all"
        case weeklyOpus = "weekly_opus"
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
    var title: String? = nil
}

extension LimitGauge {
    var displayTitle: String {
        if let title { return title }
        return switch kind {
        case .session: "Session (5 h)"
        case .weeklyAll: "Weekly — all models"
        case .weeklyOpus: "Weekly — Opus"
        case .unknown: id
        }
    }
}

/// Aggregate token activity exposed by Codex's account usage API.
struct TokenActivity: Equatable {
    var todayTokens: Int64
    var lifetimeTokens: Int64?
    var peakDailyTokens: Int64?
    var currentStreakDays: Int64?
    var dailyTokens: [DailyTokenUsage]
}

struct DailyTokenUsage: Equatable, Identifiable {
    var id: Date { date }
    var date: Date
    var tokens: Int64
}

/// Credit-based monthly spend control exposed by Codex when available.
struct CreditUsage: Equatable {
    var used: Decimal
    var limit: Decimal
    var remainingPercent: Int
    var resetsAt: Date
    var planName: String? = nil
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
