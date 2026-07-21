import Foundation
import Testing

@testable import claudething

struct SeverityTests {
    @Test func severity_ordering_escalates_from_normal_to_limited() {
        #expect(Severity.normal < .warning)
        #expect(Severity.warning < .critical)
        #expect(Severity.critical < .limited)
    }

    @Test func severity_max_picks_worst() {
        let severities: [Severity] = [.warning, .normal, .critical]
        #expect(severities.max() == .critical)
    }
}

struct MoneyTests {
    @Test func formatted_gbp_minor_units_renders_pounds_and_pence() {
        let money = Money(amountMinor: 3242, exponent: 2, currencyCode: "GBP")
        #expect(money.formatted(locale: Locale(identifier: "en_GB")) == "£32.42")
    }

    @Test func formatted_zero_exponent_renders_whole_units() {
        let money = Money(amountMinor: 7, exponent: 0, currencyCode: "GBP")
        #expect(money.formatted(locale: Locale(identifier: "en_GB")) == "£7.00")
    }
}

struct LimitGaugeKindTests {
    @Test(arguments: [
        ("session", LimitGauge.Kind.session),
        ("weekly_all", LimitGauge.Kind.weeklyAll),
        ("weekly_opus", LimitGauge.Kind.weeklyOpus),
        ("tangelo_surprise", LimitGauge.Kind.unknown),
    ])
    func kind_maps_raw_strings_tolerantly(raw: String, expected: LimitGauge.Kind) {
        #expect(LimitGauge.Kind(raw: raw) == expected)
    }
}
