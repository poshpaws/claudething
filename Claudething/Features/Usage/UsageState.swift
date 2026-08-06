import Foundation

/// Single source of truth rendered by the menu bar label and popover.
struct UsageState: Equatable {
    enum Mode: Equatable {
        case loading
        case live
        case transcriptOnly
        case stale
        case reauthRequired
        case unavailable(String)
    }

    var mode: Mode = .loading
    var limits: [LimitGauge] = []
    var creditSpend: Money?
    var estimate: SpendEstimate?
    var tokenActivity: TokenActivity?
    var creditUsage: CreditUsage?
    var lastUpdated: Date?

    /// Drives the menu bar icon tint — worst severity among active limits.
    var worstActiveSeverity: Severity {
        limits.filter(\.isActive).map(\.severity).max() ?? .normal
    }

    /// Percentage shown beside the menu bar icon, from the active limit.
    var activePercent: Int? {
        limits.first(where: \.isActive)?.percent
    }
}
