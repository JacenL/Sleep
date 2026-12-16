import Foundation
import Testing
@testable import SleepScience

struct ReminderPlanTests {
    private let clock = TestClock()

    private func schedule(at now: Date, history: Bool = true, wake: ClockTime? = nil,
                          hours: ReminderPreferences.QuietHours? = nil,
                          enabled: Set<EnergyEvent.Kind> = Set(EnergyEvent.Kind.allCases)) -> [SleepReminder] {
        let first = clock.adding(days: -20, to: clock.calendar.startOfDay(for: now))
        let episodes = history ? clock.nightlyEpisodes(firstWakeDay: first, nights: 21, hours: 8) : []
        let days = DayAssigner.days(from: episodes, firstDay: first, lastDay: now, calendar: clock.calendar)
        let plan = SleepPlan(days: days, now: now, calendar: clock.calendar, targetHours: 8, allowanceMinutes: 0)
        return SleepReminder.upcoming(days: days, plan: plan, preferences: .init(fixedWake: wake),
                                      reminders: .init(enabled: enabled, quietHours: hours), now: now,
                                      calendar: clock.calendar)
    }

    @Test func regularScheduleUsesOnlyPredictedPeaksAndWindDown() {
        let now = clock.date(2026, 4, 21, 12)
        let reminders = schedule(at: now)
        #expect(reminders.map(\.kind) == [.dailyPeak, .windDown, .dailyPeak, .windDown])
        #expect(reminders[0].date == clock.date(2026, 4, 21, 16, 40))
        #expect(reminders[1].date == clock.date(2026, 4, 21, 21, 30))
        #expect(reminders.allSatisfy { $0.date > now && $0.date.timeIntervalSince(now) <= 48 * 3600 })
        #expect(schedule(at: now, enabled: []).isEmpty)
        #expect(schedule(at: now, enabled: [.morningPeak, .afternoonDip, .eveningPeak]).isEmpty)
    }

    @Test func noHistoryRequiresAPlanAndCannotInventEnergyEvents() {
        let now = clock.date(2026, 4, 21, 20, 30)
        #expect(schedule(at: now, history: false).isEmpty)
        let reminders = schedule(at: now, history: false, wake: ClockTime(hour: 6, minute: 0))
        #expect(reminders.map(\.kind) == [.windDown, .windDown])
        #expect(reminders.map(\.date) == [clock.date(2026, 4, 22, 20, 30), clock.date(2026, 4, 23, 20, 30)])
    }

    @Test func quietPeriodsCanCrossMidnightAndSilenceAllDay() {
        let now = clock.date(2026, 4, 21, 12)
        let start = ClockTime(hour: 21, minute: 30)
        let end = ClockTime(hour: 7, minute: 0)
        let overnight = ReminderPreferences.QuietHours(start: start, end: end)
        #expect(overnight.contains(start))
        #expect(!overnight.contains(end))
        #expect(overnight.contains(ClockTime(hour: 1, minute: 0)))
        #expect(schedule(at: now, hours: overnight).map(\.kind) == [.dailyPeak, .dailyPeak])
        #expect(schedule(at: now, hours: .init(start: end, end: start)).map(\.kind) == [.windDown, .windDown])
        #expect(schedule(at: now, hours: .init(start: start, end: start)).isEmpty)
    }

    @Test func plannedAndHabitualSleepAreBothQuiet() {
        let now = clock.date(2026, 4, 21, 12)
        // Wake at midnight means a planned 16:00 bedtime, before the usual peak.
        let early = schedule(at: now, wake: ClockTime(hour: 0, minute: 0))
        #expect(early.map(\.kind) == [.windDown, .windDown])
        #expect(early.first?.date == clock.date(2026, 4, 21, 14, 30))
        // The 00:30 prompt for a 02:00 bedtime falls inside habitual sleep.
        let late = schedule(at: now, wake: ClockTime(hour: 10, minute: 0))
        #expect(late.map(\.kind) == [.dailyPeak, .dailyPeak])
    }

    @Test func rollingHorizonAndWindDownAcrossBothClockChanges() {
        let wake = ClockTime(hour: 7, minute: 0)
        let spring = clock.date(2026, 3, 7, 21, 0)
        let forward = schedule(at: spring, history: false, wake: wake)
        #expect(forward.map(\.date) == [clock.date(2026, 3, 8, 21, 30), clock.date(2026, 3, 9, 21, 30)])
        let fall = clock.date(2026, 10, 31, 21, 0)
        let backward = schedule(at: fall, history: false, wake: wake)
        #expect(backward.map(\.date) == [clock.date(2026, 10, 31, 22, 30), clock.date(2026, 11, 1, 21, 30)])
    }
}
