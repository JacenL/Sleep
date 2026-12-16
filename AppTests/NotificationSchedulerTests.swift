import Foundation
import SleepScience
import Testing
@testable import Sleep

@MainActor struct NotificationSchedulerTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 4, day: 21, hour: 12))!
    }
    private func snapshot(wake: Int = 7) -> Dashboard.Snapshot {
        let fixture = FixtureSleepStore(.regular, endingOn: now, calendar: calendar)
        let history = SleepHistoryView(records: fixture.allRecords(), firstDay: calendar.date(byAdding: .day, value: -20, to: now)!,
                                       lastDay: now, calendar: calendar)
        return Dashboard.Snapshot(history, need: 8, now: now, calendar: calendar,
                                  preferences: .init(fixedWake: ClockTime(hour: wake, minute: 0)))
    }

    @Test func permissionIsExplicitAndRevocationRemovesOnlyOurRequests() async throws {
        let center = MemoryReminderCenter()
        center.decision = .denied
        center.pending["unrelated"] = SleepReminder(kind: .dailyPeak, date: now)
        let scheduler = NotificationScheduler(center: center)
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(center.requests == 0)
        try await scheduler.save(.init(enabled: [.windDown]))
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(center.requests == 1)
        #expect(scheduler.access == .denied)
        #expect(scheduler.upcoming.isEmpty)
        center.authorization = .allowed
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(scheduler.upcoming.count == 2)
        center.authorization = .denied
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(center.requests == 1)
        #expect(Set(center.pending.keys) == ["unrelated"])
    }

    @Test func refreshIsIdempotentAndKeepsOnlyTheNewPlan() async throws {
        let center = MemoryReminderCenter()
        let scheduler = NotificationScheduler(center: center)
        try await scheduler.save(.init(enabled: [.dailyPeak, .windDown]))
        for _ in 0..<3 { await scheduler.refresh(snapshot(), paused: false, calendar: calendar) }
        #expect(center.additions == 4)
        let original = scheduler.upcoming
        await scheduler.refresh(snapshot(wake: 6), paused: false, calendar: calendar)
        #expect(center.additions == 6)
        #expect(center.pending.count == 4)
        #expect(scheduler.upcoming.filter { $0.kind == .dailyPeak } == original.filter { $0.kind == .dailyPeak })
        #expect(Set(center.pending.values) == Set(scheduler.upcoming))
        #expect(original.filter { $0.kind == .windDown }.allSatisfy { !center.pending.values.contains($0) })
        await scheduler.refresh(snapshot(), paused: true, calendar: calendar)
        #expect(scheduler.paused)
        #expect(center.pending.isEmpty)
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(scheduler.upcoming == original)
        try await scheduler.save(.init())
        #expect(center.pending.isEmpty)
    }

    @Test func loggedBedtimePausesThePlanUntilWakeUp() async throws {
        let center = MemoryReminderCenter()
        let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(),
                                 reminders: NotificationScheduler(center: center))
        try env.saveWakePreferences(.init(fixedWake: ClockTime(hour: 7, minute: 0)))
        try await env.reminders.save(.init(enabled: [.windDown]))
        await env.refreshReminders()
        #expect(!center.pending.isEmpty)
        _ = try env.manual.logBedtime(at: Date.now.addingTimeInterval(-8 * 3600))
        await env.refreshReminders()
        #expect(center.pending.isEmpty)
        #expect(env.reminders.paused)
        _ = try env.manual.logWakeUp(at: .now)
        await env.refreshReminders()
        #expect(!env.reminders.paused)
        #expect(!center.pending.isEmpty)
    }

    @Test func delayedReadsCannotRestoreAnOldPlanOrResumeAfterBedtime() async throws {
        let center = MemoryReminderCenter()
        let scheduler = NotificationScheduler(center: center)
        try await scheduler.save(.init(enabled: [.windDown]))
        let slow = scheduler.beginRead()
        let fast = scheduler.beginRead()
        await scheduler.refresh(snapshot(wake: 6), paused: false, calendar: calendar, read: fast)
        let current = center.pending
        #expect(current.count == 2)
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar, read: slow)
        #expect(center.pending == current)
        let pending = scheduler.beginRead()
        await scheduler.refresh(nil, paused: true, calendar: calendar)
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar, read: pending)
        #expect(center.pending.isEmpty)
        #expect(scheduler.paused)
    }

    @Test func savesPreferencesWithoutPersistingForecastData() async throws {
        let suite = "sleep-reminders-test-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = MemoryReminderCenter()
        let scheduler = NotificationScheduler(center: center, defaults: defaults)
        let selection = ReminderPreferences(enabled: [.dailyPeak], quietHours: .init(start: .init(hour: 12, minute: 0),
                                                                                     end: .init(hour: 18, minute: 30)))
        try await scheduler.save(selection)
        let reopened = NotificationScheduler(center: center, defaults: defaults)
        #expect(reopened.preferences == selection)
        await reopened.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(reopened.upcoming.isEmpty)
        #expect(center.requests == 1)
    }

    @Test func failedSubmissionsAreRetriedAndNeverReportedAsScheduled() async throws {
        let center = MemoryReminderCenter()
        let scheduler = NotificationScheduler(center: center)
        try await scheduler.save(.init(enabled: [.windDown]))
        center.addFailure = CocoaError(.fileWriteUnknown)
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(scheduler.error != nil)
        #expect(scheduler.upcoming.isEmpty)
        center.addFailure = nil
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(scheduler.upcoming.count == 2)
        #expect(scheduler.error == nil)
        await scheduler.refresh(nil, paused: false, calendar: calendar)
        #expect(center.pending.isEmpty)
    }

    @Test func travelReplacesOldRequestsAndPreservesLocalWindDown() async throws {
        let center = MemoryReminderCenter()
        let scheduler = NotificationScheduler(center: center)
        try await scheduler.save(.init(enabled: [.windDown]))
        var pacific = calendar
        pacific.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        for zone in [calendar, pacific] {
            let history = SleepHistoryView(records: SleepRecords(), firstDay: now, lastDay: now, calendar: zone)
            let day = Dashboard.Snapshot(history, need: 8, now: now, calendar: zone,
                                         preferences: .init(fixedWake: ClockTime(hour: 7, minute: 0)))
            await scheduler.refresh(day, paused: false, calendar: zone)
            #expect(center.pending.count == 2)
            for event in center.pending.values {
                #expect(ClockTime(of: event.date, in: zone) == ClockTime(hour: 21, minute: 30))
            }
        }
        #expect(center.additions == 4)
    }

    @Test func triggersPreserveAbsoluteTimesAlongBothSidesOfTheRepeatedHour() throws {
        let first = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 1, minute: 30)))
        for date in [first, first.addingTimeInterval(3600)] {
            let trigger = DeviceReminderCenter.trigger(for: date)
            #expect(!trigger.repeats)
            let parts = trigger.dateComponents
            #expect(parts.calendar?.date(from: parts) == date)
            #expect(parts.timeZone?.secondsFromGMT() == 0)
        }
    }
}
