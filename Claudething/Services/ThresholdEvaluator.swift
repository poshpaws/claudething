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
    /// `resetsAt` is rounded to this bucket before keying, so a server that
    /// jitters the timestamp by a few seconds between polls (observed while
    /// pegged at 100%) doesn't look like a new window and refire the same
    /// threshold every poll. An actual window reset moves `resetsAt` by far
    /// more than this.
    private static let resetBucketSize: TimeInterval = 60

    private var fired: Set<String> = []

    mutating func evaluate(_ limits: [LimitGauge], thresholds: [Int]) -> [ThresholdCrossing] {
        var crossings: [ThresholdCrossing] = []
        for gauge in limits {
            for threshold in thresholds.sorted() where gauge.percent >= threshold {
                let bucket = (gauge.resetsAt.timeIntervalSince1970 / Self.resetBucketSize).rounded()
                let key = "\(gauge.id)-\(threshold)-\(bucket)"
                guard !fired.contains(key) else { continue }
                fired.insert(key)
                crossings.append(ThresholdCrossing(gauge: gauge, threshold: threshold))
            }
        }
        return crossings
    }
}
