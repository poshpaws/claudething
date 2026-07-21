import Foundation

/// Limit severity as computed by the usage endpoint. Local thresholds may
/// escalate a severity, never soften it.
enum Severity: String, Comparable, CaseIterable {
    case normal, warning, critical, limited

    private var rank: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    static func < (lhs: Severity, rhs: Severity) -> Bool {
        lhs.rank < rhs.rank
    }
}
