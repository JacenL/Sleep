import Foundation
import Testing
@testable import SleepScience

struct AlertnessComparisonTests {
    private let clock = TestClock()
    private typealias Observation = AlertnessComparison.Observation

    private func report(_ minute: Int, rating: Int, raw: Double, baseline: Double, limited: Bool = false,
                        midpoint: Double? = nil, day: Int = 1, zone: String = "America/New_York", version: String = "v1") -> Observation {
        let date = clock.date(2026, 4, 1, 8).addingTimeInterval(Double(minute * 60))
        let reading = AlertnessReading(wakingDay: clock.day(2026, 4, day), predicted: raw, clockOnly: baseline,
                                       restedFraction: 1, limitedHistory: limited, midpointPrediction: midpoint)
        return Observation(date: date, zone: zone, version: version, rating: rating, reading: reading)
    }

    @Test func oppositeScalesAndConsecutivePairs() {
        let first = report(0, rating: 2, raw: 10, baseline: 1)
        let second = report(20, rating: 7, raw: 8, baseline: 2)
        let third = report(60, rating: 4, raw: 9, baseline: 2, limited: true)
        let result = AlertnessComparison([third, first, second])
        #expect(result.pairs == 2)
        #expect(result.forecast.matched == 2)
        #expect(result.clock.reversed == 1)
        #expect(result.clock.tied == 1)
        #expect(result.daysCompared == 1)
        #expect(result.limitedPairs == 1)
    }

    @Test func equalRatingsAndOverlapDoNotCountAsSuccess() {
        let result = AlertnessComparison([
            report(0, rating: 4, raw: 10, baseline: 1),
            report(4, rating: 2, raw: 11, baseline: 0),
            report(5, rating: 4, raw: 6, baseline: 3),
            report(10, rating: 3, raw: 6, baseline: 5)
        ])
        #expect(result.sameRating == 1)
        #expect(result.overlapping == 1)
        #expect(result.pairs == 1)
        #expect(result.forecast.matched == 0)
        #expect(result.forecast.tied == 1)
        #expect(result.clock.matched == 1)
    }

    @Test func gapsTravelAndVersionChangesBreakTheComparison() {
        let a = report(0, rating: 2, raw: 13, baseline: 1)
        let noReading = Observation(date: a.date.addingTimeInterval(600), zone: a.zone,
                                    version: a.version, rating: 8, reading: nil)
        let result = AlertnessComparison([
            a, noReading, report(20, rating: 7, raw: 10, baseline: 3),
            report(30, rating: 1, raw: 11, baseline: 4, zone: "America/Toronto"),
            report(50, rating: 5, raw: 13, baseline: 2),
            report(60, rating: 2, raw: 10, baseline: 3, version: "v2"),
            report(1440, rating: 6, raw: 8, baseline: 1, day: 2, version: "v2")
        ])
        #expect(result.missing == 1)
        #expect(result.pairs == 0)
        #expect(result.daysCompared == 0)
    }

    @Test func exactSubmissionTimeUsesTheDashboardModelAndFixedClockPhase() throws {
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 17,
                                             onset: ClockTime(hour: 1, minute: 0), hours: 8)
        let instant = clock.date(2026, 4, 17, 16, 48)
        let forecast = EnergyForecaster(calendar: clock.calendar).forecast(episodes: episodes, for: instant, now: instant)
        let result = try #require(forecast.checkInReading(at: instant, calendar: clock.calendar))
        #expect(result.restedFraction == forecast.nowPercent)
        #expect(abs(result.clockOnly - 2.5) < 1e-10)
        #expect(!result.limitedHistory)
        #expect(forecast.checkInReading(at: forecast.wake.addingTimeInterval(-1), calendar: clock.calendar) == nil)
        #expect(forecast.checkInReading(at: forecast.bedtime.addingTimeInterval(1), calendar: clock.calendar) == nil)
        let late = clock.date(2026, 4, 18, 0, 15)
        #expect(forecast.checkInReading(at: late, calendar: clock.calendar)?.wakingDay == forecast.day)
    }

    @Test func missingWarmUpNightRemainsVisibleInTheCheckInAfterRecordedSleep() throws {
        let instant = clock.date(2026, 4, 17, 14, 20)
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 17, hours: 8, skipping: [10])
        let forecast = EnergyForecaster(calendar: clock.calendar).forecast(episodes: episodes, for: instant)
        // Local confidence resumes at the next main sleep. The forecast still
        // used an assumed night, as indicated on the Energy screen.
        #expect(forecast.confidence == .normal)
        let reading = try #require(forecast.checkInReading(at: instant, calendar: clock.calendar))
        #expect(reading.limitedHistory)
    }

    @Test func noComparisonWhileAsleep() {
        let instant = clock.date(2026, 4, 17, 14, 20)
        let nap = SleepEpisode(fragments: [DateInterval(start: instant, duration: 1800)],
                               quality: .recorded, origins: [.healthKit])
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 17, hours: 8)
        let forecaster = EnergyForecaster(calendar: clock.calendar)
        let forecast = forecaster.forecast(episodes: episodes + [nap], for: instant, now: instant)
        #expect(forecast.checkInReading(at: instant, calendar: clock.calendar) == nil)
        #expect(forecast.nowPercent == nil)
        let end = forecaster.forecast(episodes: episodes + [nap], for: instant, now: nap.end)
        #expect(end.nowPercent != nil)
        #expect(end.nowPercent == end.checkInReading(at: nap.end, calendar: clock.calendar)?.restedFraction)
    }

    @Test func midpointMatchesIndependentForecastAndNeedsBothSources() throws {
        let instant = clock.date(2026, 4, 17, 15)
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 17, hours: 8, skipping: [10])
        func reading(_ type: IngreCircadianType?, _ history: [SleepEpisode]) -> AlertnessReading? {
            EnergyForecaster(circadianType: type, calendar: clock.calendar, estimates: .live)
                .forecast(episodes: history, for: instant).checkInReading(at: instant, calendar: clock.calendar)
        }
        let rated = try #require(reading(.evening, episodes))
        let observed = try #require(reading(nil, episodes))
        #expect(rated.midpointPrediction == observed.predicted)
        #expect(rated.predicted != observed.predicted)
        #expect(observed.midpointPrediction == nil)
        #expect(reading(.evening, [])?.midpointPrediction == nil)
    }

    @Test func compareOnlyIdenticalEligiblePairs() {
        let result = AlertnessComparison([
            report(0, rating: 2, raw: 8, baseline: 1, midpoint: 6),
            report(5, rating: 3, raw: 7, baseline: 1),
            report(10, rating: 4, raw: 6, baseline: 1, midpoint: 7),
            report(15, rating: 5, raw: 5, baseline: 1, limited: true, midpoint: 8),
            report(20, rating: 6, raw: 5, baseline: 1, midpoint: 7),
            report(25, rating: 7, raw: 4, baseline: 1, midpoint: 6, version: "other")
        ])
        #expect(result.pairs == 4)
        #expect(result.pairedClocks == 2)
        #expect(result.pairedClockDays == 1)
        #expect(result.pairedClockLimited == 2)
        #expect(result.ratedType.matched == 1 && result.ratedType.tied == 1)
        #expect(result.midpoint.reversed == 1 && result.midpoint.matched == 1)
    }
}

struct ShortTermEstimateTests {
    let clock = TestClock()

    @Test func coffeeAnchorCapAndExclusions() {
        let time = clock.date(2026, 3, 8, 1, 30)
        let hour = clock.date(2026, 3, 8, 3, 30)
        let coffee = CaffeineIntake(time: time, milligrams: 80)
        let effects = ShortTermEstimates(doses: [coffee])
        #expect(effects.benefit(at: time.addingTimeInterval(-1)) == 0)
        #expect(effects.benefit(at: time) == 0)
        #expect(abs(effects.benefit(at: hour) - 1.25 / 0.6) < 1e-9)
        #expect(effects.benefit(at: time.addingTimeInterval(6 * 3600)) < effects.benefit(at: hour))
        #expect(effects.benefit(at: time.addingTimeInterval(24 * 3600)) == 0)
        let stack = ShortTermEstimates(doses: Array(repeating: coffee, count: 20))
        #expect(abs(stack.benefit(at: hour) - 3.2) < 1e-9)
        let invalid = ShortTermEstimates(doses: [0, -1, .nan, .infinity, 601].map {
            CaffeineIntake(time: time, milligrams: $0)
        }, unknown: 1)
        #expect(invalid.skipped == 6)
        #expect(invalid.benefit(at: hour) == 0)
        #expect(ShortTermEstimates(caffeine: false, doses: [coffee]).benefit(at: hour) == 0)
    }

    @Test func wakingEstimateRequiresARecordedWakeAndDecays() throws {
        let day = clock.date(2026, 5, 18)
        let nights = clock.nightlyEpisodes(firstWakeDay: day, nights: 1, hours: 8)
        let model = EnergyForecaster(circadianType: nil, calendar: clock.calendar, shortTerm: .init())
        let wake = nights[0].end
        let forecast = model.forecast(episodes: nights, for: day, now: wake)
        let baseline = EnergyForecaster(calendar: clock.calendar).forecast(episodes: nights, for: day, now: wake)
        #expect(forecast.referencePeak == baseline.referencePeak)
        #expect(forecast.sleepOnlyNowPercent == baseline.nowPercent)
        let first = try #require(forecast.curve.first)
        #expect(abs(first.inertia + 1 / 0.6) < 1e-9)
        #expect(abs(forecast.curve[12].inertia + (1 / 0.6) * exp(-60.0 / 20.2)) < 1e-9)
        #expect(model.forecast(episodes: [], for: day).curve.allSatisfy { $0.inertia == 0 })
        #expect(baseline.curve.allSatisfy { $0.inertia == 0 && $0.caffeine == 0 })
    }

    @Test func napLengthAndDoseTiming() throws {
        let day = clock.date(2026, 5, 18)
        let nights = clock.nightlyEpisodes(firstWakeDay: day, nights: 1, hours: 8)
        let end = clock.date(2026, 5, 18, 14)
        let dose = CaffeineIntake(time: end.addingTimeInterval(-3600), milligrams: 80)
        let model = EnergyForecaster(circadianType: .morning, calendar: clock.calendar, shortTerm: .init(doses: [dose]))
        for minutes in [10, 30, 60] {
            let nap = SleepEpisode(fragments: [.init(start: end.addingTimeInterval(-Double(minutes * 60)), end: end)],
                                   quality: .manual, origins: [.typed])
            let forecast = model.forecast(episodes: nights + [nap], for: day, now: end)
            let asleep = forecast.curve.filter(\.isAsleep)
            #expect(!asleep.isEmpty)
            #expect(asleep.allSatisfy { $0.inertia == 0 && $0.caffeine == 0 })
            let wake = try #require(forecast.curve.first { $0.time == end })
            #expect((wake.inertia < 0) == (minutes >= 30))
            #expect(abs(wake.caffeine - 1.25 / 0.6) < 1e-9)
            let reading = try #require(forecast.checkInReading(at: end, calendar: clock.calendar))
            #expect(reading.predicted == wake.alertness)
            #expect(reading.restedFraction == forecast.nowPercent)
            #expect(reading.sleepOnly == wake.homeostatic + wake.circadian + wake.ultradian)
        }
    }
}

extension ShortTermEstimateTests {
    @Test func comparisonNeedsDisagreementAndFrozenBaselines() {
        let day = clock.day(2026, 5, 18)
        func report(_ minute: Int, rating: Int, adjusted: Double, original: Double?,
                    version: String = "tpm-v1.3-wc") -> AlertnessComparison.Observation {
            let reading = AlertnessReading(wakingDay: day, predicted: adjusted, clockOnly: 0,
                                           restedFraction: 0.8, limitedHistory: false, sleepOnly: original)
            return .init(date: day.addingTimeInterval(Double(minute * 60)), zone: "UTC",
                         version: version, rating: rating, reading: reading)
        }
        let first = report(600, rating: 6, adjusted: 8, original: 8)
        let last = report(660, rating: 4, adjusted: 9, original: 7)
        let result = AlertnessComparison([last, first])
        #expect(result.withEstimates.matched == 1 && result.sleepOnly.reversed == 1)
        #expect(result.estimateDays == 1 && result.estimatePairs == 1)
        for other in [report(660, rating: 4, adjusted: 9, original: 8.5),
                      report(660, rating: 4, adjusted: 9, original: nil),
                      report(660, rating: 4, adjusted: 9, original: 7, version: "tpm-v1.3-w"),
                      report(601, rating: 4, adjusted: 9, original: 7)] {
            #expect(AlertnessComparison([first, other]).estimatePairs == 0)
        }
    }

    @Test func overnightCoffeeUsesElapsedTimeAcrossMidnightAndZoneChanges() {
        let coffee = CaffeineIntake(time: clock.date(2026, 5, 18, 23, 30), milligrams: 80)
        let input = ShortTermEstimates(doses: [coffee])
        let next = clock.date(2026, 5, 19, 0, 30)
        let away = TestClock(timeZone: "Europe/London").date(2026, 5, 19, 5, 30)
        #expect(next == away)
        #expect(abs(input.benefit(at: away) - 1.25 / 0.6) < 1e-9)
        #expect(input.benefit(at: next) == input.benefit(at: away))
    }
}
