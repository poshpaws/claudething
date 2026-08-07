import Foundation
import Testing

@testable import claudething

private func gauge(percent: Int, resetsAt: Date = Date(timeIntervalSince1970: 100)) -> LimitGauge {
    LimitGauge(
        id: "session", kind: .session, percent: percent, severity: .normal,
        resetsAt: resetsAt, isActive: true
    )
}

struct ThresholdEvaluatorTests {
    @Test func crossing_a_threshold_for_the_first_time_fires() {
        var evaluator = ThresholdEvaluator()
        let crossings = evaluator.evaluate([gauge(percent: 80)], thresholds: [75, 90])
        #expect(crossings.map(\.threshold) == [75])
    }

    @Test func same_percent_again_does_not_refire() {
        var evaluator = ThresholdEvaluator()
        _ = evaluator.evaluate([gauge(percent: 80)], thresholds: [75, 90])
        let second = evaluator.evaluate([gauge(percent: 80)], thresholds: [75, 90])
        #expect(second.isEmpty)
    }

    @Test func rising_past_a_second_threshold_fires_only_the_new_one() {
        var evaluator = ThresholdEvaluator()
        _ = evaluator.evaluate([gauge(percent: 80)], thresholds: [75, 90])
        let second = evaluator.evaluate([gauge(percent: 95)], thresholds: [75, 90])
        #expect(second.map(\.threshold) == [90])
    }

    @Test func below_every_threshold_fires_nothing() {
        var evaluator = ThresholdEvaluator()
        let crossings = evaluator.evaluate([gauge(percent: 40)], thresholds: [75, 90])
        #expect(crossings.isEmpty)
    }

    @Test func window_reset_rearms_the_same_threshold() {
        var evaluator = ThresholdEvaluator()
        _ = evaluator.evaluate([gauge(percent: 80, resetsAt: .init(timeIntervalSince1970: 100))], thresholds: [75])
        let afterReset = evaluator.evaluate(
            [gauge(percent: 80, resetsAt: .init(timeIntervalSince1970: 200))], thresholds: [75]
        )
        #expect(afterReset.map(\.threshold) == [75])
    }

    @Test func resetsAt_jitter_within_same_window_does_not_refire() {
        // Pegged at 100%, server can wobble resets_at by a few seconds
        // between polls without an actual new window starting.
        var evaluator = ThresholdEvaluator()
        _ = evaluator.evaluate([gauge(percent: 100, resetsAt: .init(timeIntervalSince1970: 100))], thresholds: [90])
        let jittered = evaluator.evaluate(
            [gauge(percent: 100, resetsAt: .init(timeIntervalSince1970: 107))], thresholds: [90]
        )
        #expect(jittered.isEmpty)
    }

    @Test func inactive_limit_still_notifies() {
        // The weekly limit routinely sits above common thresholds while
        // is_active is false (the endpoint marks only one "primary" window
        // active) — a user watching weekly spend still wants the warning.
        var evaluator = ThresholdEvaluator()
        let inactive = LimitGauge(
            id: "weekly_all", kind: .weeklyAll, percent: 95, severity: .critical,
            resetsAt: .init(timeIntervalSince1970: 1), isActive: false
        )
        #expect(evaluator.evaluate([inactive], thresholds: [75]).map(\.threshold) == [75])
    }
}

struct LimitGaugeDisplayTitleTests {
    @Test(arguments: [
        (LimitGauge.Kind.session, "Session (5 h)"),
        (.weeklyAll, "Weekly — all models"),
        (.weeklyOpus, "Weekly — Opus"),
    ])
    func known_kinds_have_readable_titles(kind: LimitGauge.Kind, expected: String) {
        let gauge = LimitGauge(id: "x", kind: kind, percent: 0, severity: .normal, resetsAt: .now, isActive: true)
        #expect(gauge.displayTitle == expected)
    }

    @Test func unknown_kind_falls_back_to_raw_id() {
        let gauge = LimitGauge(id: "banana", kind: .unknown, percent: 0, severity: .normal, resetsAt: .now, isActive: true)
        #expect(gauge.displayTitle == "banana")
    }
}
