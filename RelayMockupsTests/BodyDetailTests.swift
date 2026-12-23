import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct BodyDetailTests {
    @Test func compositionUsesLatestAvailableStatsAndOnlyRecentFatForTrend() throws {
        let days: [DayKey: BodyCompositionDay] = [
            "2026-10-12": .init(bodyFatPercent: 30.1),
            "2026-10-17": .init(bodyFatPercent: 29.2),
            "2026-11-08": .init(bmi: 32),
            "2026-11-09": .init(bodyFatPercent: 27.9),
            "2026-11-11": .init(leanMassLB: 147.2),
            "2026-11-14": .init(bodyFatPercent: 25)
        ]
        let summary = try #require(BodyCompositionSummary(days: days, recentStart: "2026-10-15",
                                                          through: "2026-11-13", unit: .lb))
        #expect(summary.bodyFat == "27.9")
        #expect(summary.leanMass == "147.2")
        #expect(summary.bmi == "32.0")
        #expect(summary.trend == "Body fat 29.2% → 27.9% since Oct 17.")

        let metric = try #require(BodyCompositionSummary(days: days, recentStart: "2026-11-08",
                                                         through: "2026-11-13", unit: .kg))
        #expect(metric.leanMass == "66.8")
        #expect(metric.trend == nil)
        #expect(BodyCompositionSummary(days: ["2026-11-11": .init(leanMassLB: 147.2)],
                                       recentStart: "2026-10-15", through: "2026-11-13", unit: .lb) == nil)
    }

    @Test func weightChangeShowsLatestAndFirstDateInDisplayUnits() throws {
        let first = try #require(Clock.date(fromKey: "2026-08-02"))
        #expect(WeightTrendText.rangeChange(latest: 203.9, first: 215, since: first, unit: .lb)
                == "203.9 lb · −11.1 since Aug 2")
        #expect(WeightTrendText.rangeChange(latest: 215, first: 203.9, since: first, unit: .kg)
                == "97.5 kg · +5.0 since Aug 2")
    }

    @Test func weighInRowUsesShortDateAndOptionalSameDayFat() throws {
        let date = try #require(Clock.date(fromKey: "2026-11-11"))
        let point = MetricPoint(day: "2026-11-11", date: date, value: 202.4, partial: false)
        let row = try #require(BodyWeighInRow(point: point, bodyFatPercent: 27.6, unit: .lb))
        #expect(row.date == "Nov 11")
        #expect(row.bodyFat == "27.6% fat")
        #expect(row.weight == "202.4 lb")

        let withoutFat = try #require(BodyWeighInRow(point: point, bodyFatPercent: nil, unit: .kg))
        #expect(withoutFat.bodyFat == nil)
        #expect(withoutFat.weight == "91.8 kg")
        let missing = MetricPoint(day: point.day, date: point.date, value: nil, partial: false)
        #expect(BodyWeighInRow(point: missing, bodyFatPercent: 27.6, unit: .lb) == nil)
    }
}
