import Foundation
import Testing
@testable import SleepScience

/// How repeated short nights add up beside a steady eight hours (SCIENCE.md section 4.2).
@Suite struct ShortNightTrendTests {
    let clock = TestClock()

    /// Nights ending at `wake`, by length. Nil is an unknown night and zero a night with no sleep.
    func trend(_ hours: [Double?], wake: ClockTime = ClockTime(hour: 7, minute: 30), nap: Double = 0,
               from first: (Int, Int, Int) = (2031, 5, 1)) -> ShortNightTrend? {
        let days = hours.enumerated().map { index, length -> SleepDay in
            let day = clock.adding(days: index, to: clock.day(first.0, first.1, first.2))
            func sleep(_ end: ClockTime, _ hours: Double) -> SleepEpisode {
                let end = end.on(day: day, in: clock.calendar)!
                return SleepEpisode(fragments: [DateInterval(start: end.addingTimeInterval(-.hours(hours)), end: end)],
                                    quality: .estimated, origins: [.motionDetected])
            }
            return SleepDay(day: day, mainSleep: (length ?? 0) > 0 ? [sleep(wake, length!)] : [],
                            naps: nap > 0 ? [sleep(ClockTime(hour: 14, minute: 0), nap)] : [], noSleepMarked: length == 0)
        }
        let now = (days.last?.day ?? clock.day(first.0, first.1, first.2)).addingTimeInterval(.hours(12))
        return ShortNightTrend.compute(days: days, now: now, calendar: clock.calendar)
    }

    func values(_ hours: [Double?], wake: ClockTime = ClockTime(hour: 7, minute: 30), nap: Double = 0) -> [Double] {
        trend(hours, wake: wake, nap: nap)?.entries.map(\.extraLapses) ?? []
    }

    let regular = [Double?](repeating: 8, count: 7)

    @Test func eightHoursEveryNightAddNothing() {
        #expect(values(regular + regular).allSatisfy { abs($0) < 1e-6 })
    }

    /// check_mccauley.py gives 3.60 after fourteen six-hour nights and 1.36 after fourteen of seven.
    @Test func shortNightsKeepAddingUp() {
        let six = values(regular + [Double?](repeating: 6, count: 14))
        #expect(six.count == 14)
        #expect(zip(six, six.dropFirst()).allSatisfy(<))
        #expect(abs(six.last! - 3.60) < 0.01)
        #expect(abs(values(regular + [Double?](repeating: 7, count: 14)).last! - 1.36) < 0.01)
    }

    @Test func recoveryTakesMoreThanOneNight() {
        let week = values([Double?](repeating: 6, count: 7) + regular)
        #expect(week[7] > 0.7 * week[6])
        #expect(week[13] > 0.2 * week[6] && week[13] < 0.4 * week[6])
        #expect(values(regular + [Double?](repeating: 9, count: 7)).last! < 0)
    }

    /// The difference barely depends on when someone gets up, unlike the level the paper warns about.
    @Test func theUsualWakeTimeHardlyMatters() {
        let nights = regular + [Double?](repeating: 6, count: 14)
        let study = values(nights).last!
        for hour in [6, 9, 11] { #expect(abs(values(nights, wake: ClockTime(hour: hour, minute: 0)).last! - study) < 0.3) }
    }

    @Test func aNightAwakeAndNapsBothCount() {
        let night = values(regular + [8, 8, 8, 8, 8, 8, 0]).last!
        #expect(night > values(regular + [8, 8, 8, 8, 8, 8, 4]).last!)
        let short = [Double?](repeating: 6, count: 14)
        #expect(values(short, nap: 1).last! < values(short).last!)
    }

    @Test func missingNightsAreAssumedAndSaidSo() throws {
        let found = try #require(trend(regular + [6, nil, 6, 6, nil, 6, 6]))
        #expect(found.assumedNights == 2)
        #expect(found.entries.map(\.isAssumed).suffix(7) == [false, true, false, false, true, false, false])
        #expect(trend(regular + [Double?](repeating: nil, count: 8) + [6, 6]) == nil)
        #expect(trend([nil, nil, 6, 6, 6, 6, 6, 6]) == nil)
        #expect(trend([]) == nil)
    }

    /// A night not known yet isn't good news, so the trend stops at the last known one.
    @Test func tonightIsNotAssumed() throws {
        let known = regular + [Double?](repeating: 6, count: 7)
        let waiting = try #require(trend(known + [nil]))
        #expect(waiting == trend(known))
    }

    @Test func olderNightsStillCount() {
        let recent = regular + regular
        #expect(values([Double?](repeating: 4, count: 14) + recent)[0] > values(recent)[0] + 1)
    }

    @Test func clockChangesHardlyShow() throws {
        let spring = try #require(trend(regular + regular, from: (2031, 3, 3)))
        #expect(spring.entries.allSatisfy { abs($0.extraLapses) < 0.3 })
    }
}
