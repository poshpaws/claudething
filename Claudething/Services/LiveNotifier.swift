import UserNotifications

/// Delivers a local notification for each newly-crossed threshold.
@MainActor
final class LiveNotifier: Notifying {
    private var evaluator = ThresholdEvaluator()
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
        center.requestAuthorization(
            options: [.alert, .sound],
            completionHandler: Self.ignoreAuthorizationResult
        )
    }

    private nonisolated static func ignoreAuthorizationResult(_: Bool, _: (any Error)?) {}

    func evaluate(_ limits: [LimitGauge], thresholds: [Int]) {
        for crossing in evaluator.evaluate(limits, thresholds: thresholds) {
            deliver(crossing)
        }
    }

    private func deliver(_ crossing: ThresholdCrossing) {
        let content = UNMutableNotificationContent()
        content.title = crossing.gauge.displayTitle
        content.body = "\(crossing.gauge.percent)% used — resets \(crossing.gauge.resetsAt.formatted(date: .omitted, time: .shortened))"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "\(crossing.gauge.id)-\(crossing.threshold)-\(crossing.gauge.resetsAt.timeIntervalSince1970)",
            content: content,
            trigger: nil
        )
        center.add(request)
    }
}
