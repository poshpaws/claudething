import Foundation

/// A percent threshold crossed for one limit window.
struct ThresholdCrossing: Equatable {
    var gauge: LimitGauge
    var threshold: Int
}

/// Pure de-dup logic: fires each threshold once per limit window, and
/// re-arms when the window's `resetsAt` changes. Only active limits are
/// considered — the same set the menu bar icon reflects.
struct ThresholdEvaluator {
    private var fired: Set<String> = []

    mutating func evaluate(_ limits: [LimitGauge], thresholds: [Int]) -> [ThresholdCrossing] {
        var crossings: [ThresholdCrossing] = []
        for gauge in limits where gauge.isActive {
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
