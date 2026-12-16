import Foundation
import Testing
@testable import SleepScience

struct SleepPlanTests {
    let clock = TestClock()

    func plan(at now: Date, episodes: [SleepEpisode] = [], allowance: Int = 0) -> SleepPlan {
        let days = DayAssigner.days(from: episodes, firstDay: clock.adding(days: -30, to: now),
                                    lastDay: now, calendar: clock.calendar)
        return SleepPlan(days: days, now: now, calendar: clock.calendar, targetHours: 8, allowanceMinutes: allowance)
    }

    @Test func recentMedianAdaptsWithoutAssumingShortSleepIsEnough() throws {
        let history = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 7, hours: 8)
        let late = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 8), nights: 10,
                                         onset: ClockTime(hour: 3, minute: 0), hours: 6)
        let early = plan(at: clock.date(2026, 4, 7, 12), episodes: history)
        #expect(early.week(.init()).first?.wake == clock.date(2026, 4, 8, 7))
        let shifted = plan(at: clock.date(2026, 4, 17, 12), episodes: history + late, allowance: 15)
        #expect(shifted.nightsUsed == 14)
        let night = try #require(shifted.week(.init()).first)
        #expect(night.source == .recent)
        #expect(night.wake == clock.date(2026, 4, 18, 9))
        #expect(night.bed == clock.date(2026, 4, 18, 0, 45))
    }

    @Test func insufficientHistoryDoesNotPresentDefaultsAsPersonal() {
        let old = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 10, hours: 8)
        let sparse = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 22), nights: 4, hours: 8)
        let result = plan(at: clock.date(2026, 4, 25, 14), episodes: old + sparse)
        #expect(result.nightsUsed == 4)
        #expect(result.week(.init()).isEmpty)
        let chosen = result.week(.init(fixedWake: ClockTime(hour: 6, minute: 30)))
        #expect(chosen.count == 7)
        #expect(chosen.first?.source == .fixed)
        #expect(chosen.first?.bed == clock.date(2026, 4, 25, 22, 30))
    }

    @Test func overridesUseWakeWeekdayAndSkipCompletedNights() {
        let history = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 11), nights: 7, hours: 8)
        let friday = plan(at: clock.date(2026, 4, 17, 8), episodes: history)
        let week = friday.week(.init(fixedWake: ClockTime(hour: 9, minute: 0),
                                     weekdayWakes: [7: ClockTime(hour: 7, minute: 15)]))
        #expect(week.first?.source == .weekday)
        #expect(week.first?.bed == clock.date(2026, 4, 17, 23, 15))
        #expect(week.last?.wake == clock.date(2026, 4, 24, 9))
        #expect(week.filter { $0.source == .fixed }.count == 6)
    }

    @Test func overnightAndClockChangesPreserveElapsedDuration() {
        let times = SleepPlan.Preferences(fixedWake: ClockTime(hour: 7, minute: 0))
        let spring = plan(at: clock.date(2026, 3, 8, 1)).week(times)
        #expect(spring.first?.bed == clock.date(2026, 3, 7, 22))
        #expect(spring.first?.wake == clock.date(2026, 3, 8, 7))
        let fall = plan(at: clock.date(2026, 10, 31, 20)).week(times)
        #expect(fall.first?.bed == clock.date(2026, 11, 1, 0))
        #expect(fall.first?.wake == clock.date(2026, 11, 1, 7))
        let gap = plan(at: clock.date(2026, 3, 7, 12)).week(.init(fixedWake: ClockTime(hour: 2, minute: 30)))
        #expect(gap.first?.wake == clock.date(2026, 3, 8, 3))
    }
}

extension SleepPlanTests {
    @Test func fifthCompletedNightUnlocksRecentTiming() {
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 5, hours: 8)
        let early = plan(at: clock.date(2026, 4, 5, 6), episodes: episodes)
        #expect(early.nightsUsed == 4)
        #expect(early.week(.init()).isEmpty)
        let complete = plan(at: clock.date(2026, 4, 5, 7), episodes: episodes)
        #expect(complete.nightsUsed == 5)
        #expect(complete.week(.init()).first?.wake == clock.date(2026, 4, 6, 7))
    }

    @Test func oneWeekdayGoalDoesNotInventOtherNightsWhenTraveling() throws {
        let preferences = SleepPlan.Preferences(weekdayWakes: [2: ClockTime(hour: 6, minute: 45)])
        for zone in ["America/New_York", "Asia/Tokyo"] {
            let local = TestClock(timeZone: zone)
            let itinerary = SleepPlan(days: [], now: local.date(2026, 4, 19, 12), calendar: local.calendar,
                                      targetHours: 8.25, allowanceMinutes: 15)
            let nights = itinerary.week(preferences)
            #expect(nights.count == 1)
            let monday = try #require(nights.first)
            #expect(monday.wake == local.date(2026, 4, 20, 6, 45))
            #expect(monday.bed == local.date(2026, 4, 19, 22, 15))
        }
    }
}

extension SleepPlanTests {
    @Test func initialWakeYieldsToHistoryButNeverOverridesAConstraint() throws {
        var settings = SleepPlan.Preferences(usualWake: ClockTime(hour: 8, minute: 0))
        let now = clock.date(2026, 4, 17, 12)
        let sparse = plan(at: now, allowance: 15)
        let first = try #require(sparse.week(settings, previewTargetHours: 8.5).first)
        #expect(first.source == .usual)
        #expect(first.bed == clock.date(2026, 4, 17, 23, 15))
        #expect(sparse.week(settings).first?.bed == clock.date(2026, 4, 17, 23, 45))
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 13), nights: 5, hours: 8)
        let learned = plan(at: now, episodes: episodes)
        #expect(learned.week(settings).first?.source == .recent)
        #expect(learned.week(settings).first?.wake == clock.date(2026, 4, 18, 7))
        settings.fixedWake = ClockTime(hour: 6, minute: 0)
        settings.weekdayWakes[7] = ClockTime(hour: 9, minute: 30)
        for history in [sparse, learned] {
            let week = history.week(settings)
            #expect(week.first?.wake == clock.date(2026, 4, 18, 9, 30))
            #expect(week.last?.wake == clock.date(2026, 4, 24, 6))
        }
    }

    @Test func plannedWindDownReplacesOnlyTheHabitualReminder() throws {
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 17, hours: 8)
        let day = EnergyForecaster(calendar: clock.calendar).forecast(episodes: episodes, for: clock.day(2026, 4, 17))
        let history = plan(at: clock.date(2026, 4, 17, 12), episodes: episodes, allowance: 15)
        let fixed = SleepPlan.Preferences(fixedWake: ClockTime(hour: 6, minute: 0))
        let tonight = try #require(history.night(after: day, preferences: fixed))
        let events = day.displayedEvents(for: tonight)
        #expect(events.filter { $0.kind == .windDown }.map(\.time) == [clock.date(2026, 4, 17, 20, 15)])
        #expect(events.filter { $0.kind != .windDown } == day.events.filter { $0.kind != .windDown })
        #expect(day.events.first { $0.kind == .windDown }?.time == clock.date(2026, 4, 17, 21, 30))
        #expect(day.displayedEvents(for: nil) == day.events)
        let sundayOnly = SleepPlan.Preferences(weekdayWakes: [1: ClockTime(hour: 8, minute: 0)])
        #expect(plan(at: clock.date(2026, 4, 17, 12)).night(after: day, preferences: sundayOnly) == nil)
    }

    @Test func afterMidnightWindDownUsesTheSameWakeDate() throws {
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 17,
                                             onset: ClockTime(hour: 2, minute: 0), hours: 8)
        let day = EnergyForecaster(calendar: clock.calendar).forecast(episodes: episodes, for: clock.day(2026, 4, 17))
        let history = plan(at: clock.date(2026, 4, 18, 0, 10), episodes: episodes)
        let night = try #require(history.night(after: day, preferences: .init()))
        #expect(night.windDown == clock.date(2026, 4, 18, 0, 30))
        #expect(day.displayedEvents(for: night).last?.time == night.windDown)
    }
}

extension SleepPlanTests {
    @Test func allNighterSkipsTodaysWakeWithoutTeachingThePlannerAWakeTime() {
        let now = clock.date(2026, 4, 17, 6)
        let today = clock.day(2026, 4, 17)
        for day in [SleepDay(day: today, noSleepMarked: true), SleepDay(day: today, noSleepDetected: true)] {
            let plan = SleepPlan(days: [day], now: now, calendar: clock.calendar, targetHours: 8, allowanceMinutes: 0)
            #expect(plan.nightsUsed == 0)
            #expect(plan.week(.init()).isEmpty)
            let prefs = SleepPlan.Preferences(usualWake: ClockTime(hour: 8, minute: 0))
            #expect(plan.week(prefs).first?.wake == clock.date(2026, 4, 18, 8))
        }
    }
}
