import Foundation

/// A percent threshold crossed for one limit window.
struct ThresholdCrossing: Equatable {
    var gauge: LimitGauge
    var threshold: Int
}

/// Pure de-dup logic: fires each threshold once per limit window, and
/// re-arms when the window's `resetsAt` changes. Every limit is considered,
/// not just the active one — the endpoint marks only one window "active" at
/// a time, but the weekly cap routinely sits above common thresholds while
/// inactive, and a user watching it still wants the warning.
struct ThresholdEvaluator {
    private var fired: Set<String> = []

    mutating func evaluate(_ limits: [LimitGauge], thresholds: [Int]) -> [ThresholdCrossing] {
        var crossings: [ThresholdCrossing] = []
        for gauge in limits {
            for threshold in thresholds.sorted() where gauge.percent >= threshold {
                let key = "\(gauge.id)-\(threshold)-\(gauge.resetsAt.timeIntervalSince1970)"
                guard !fired.contains(key) else { continue }
                fired.insert(key)
                crossings.append(ThresholdCrossing(gauge: gauge, threshold: threshold))
            }
        }
        return crossings
    }
}
