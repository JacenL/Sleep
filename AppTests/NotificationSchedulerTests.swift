import Foundation
import SleepScience
import Testing
import UserNotifications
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

/// Check-in prompts: scheduled like reminders, but their own kind of request, and their own
/// switch. The owner agreed to them on the understanding that missing one costs nothing.
@MainActor struct CheckInSchedulingTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 4, day: 21, hour: 9))! }
    private func snapshot() -> Dashboard.Snapshot {
        let fixture = FixtureSleepStore(.regular, endingOn: now, calendar: calendar)
        let history = SleepHistoryView(records: fixture.allRecords(),
                                       firstDay: calendar.date(byAdding: .day, value: -20, to: now)!,
                                       lastDay: now, calendar: calendar)
        return Dashboard.Snapshot(history, need: 8, now: now, calendar: calendar,
                                  preferences: .init(fixedWake: ClockTime(hour: 7, minute: 0)),
                                  circadianType: .evening)
    }

    @Test func promptsAreScheduledOnlyWhenAskedFor() async throws {
        let center = MemoryReminderCenter()
        center.authorization = .allowed
        let scheduler = NotificationScheduler(center: center)
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(center.pendingCheckIns.isEmpty)

        try await scheduler.save(.init(checkInsPerDay: 3))
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(!scheduler.upcomingCheckIns.isEmpty)
        #expect(center.pendingCheckIns.count == scheduler.upcomingCheckIns.count)
        #expect(center.pendingCheckIns.keys.allSatisfy { $0.hasPrefix(NotificationScheduler.checkInPrefix) })
        // Every prompt is in the future and inside the horizon the scheduler promises.
        for time in scheduler.upcomingCheckIns {
            #expect(time > now)
            #expect(time <= now.addingTimeInterval(DisplayConventions.reminderHorizon))
        }
        // Asking twice changes nothing: the same times keep the same identifiers.
        let additions = center.additions
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(center.additions == additions)
    }

    @Test func turningThemOffRemovesTheirRequestsAndLeavesRemindersAlone() async throws {
        let center = MemoryReminderCenter()
        center.authorization = .allowed
        let scheduler = NotificationScheduler(center: center)
        try await scheduler.save(.init(enabled: [.windDown], checkInsPerDay: 2))
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(!center.pendingCheckIns.isEmpty)
        #expect(!center.pending.isEmpty)

        try await scheduler.save(.init(enabled: [.windDown]))
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(center.pendingCheckIns.isEmpty)
        #expect(!center.pending.isEmpty)
    }

    /// The owner asked for check-ins to be set up, not offered, so the first run of this version
    /// switches them on. Once. Turning them off must stick.
    @Test func checkInsAreSetUpOnceOnFirstRun() async throws {
        let suite = "test.checkins." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let first = NotificationScheduler(center: MemoryReminderCenter(), defaults: defaults)
        #expect(first.preferences.checkInsPerDay == DisplayConventions.defaultCheckInsPerDay)

        try await first.save(.init(checkInsPerDay: 0))
        let second = NotificationScheduler(center: MemoryReminderCenter(), defaults: defaults)
        #expect(second.preferences.checkInsPerDay == 0)
        #expect(!second.preferences.wantsNotifications)
    }

    /// Preferences stored before check-ins existed must still decode, or someone's reminders
    /// would silently switch themselves off on update.
    @Test func olderStoredPreferencesStillDecode() throws {
        let old = #"{"enabled":["windDown"]}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ReminderPreferences.self, from: old)
        #expect(decoded.enabled == [.windDown])
        #expect(decoded.checkInsPerDay == 0)
        #expect(decoded.wantsNotifications)
    }
}

/// Tapping a check-in prompt, and nothing else, opens the rating form.
@MainActor struct CheckInRouteTests {
    @Test func onlyATapOnACheckInOpensTheForm() {
        let route = CheckInRoute.shared
        route.requested = false
        #expect(!route.handle(category: "something.else", action: CheckInNotification.openAction))
        #expect(!route.requested)
        #expect(!route.handle(category: CheckInNotification.category, action: UNNotificationDismissActionIdentifier))
        #expect(!route.requested)
        #expect(route.handle(category: CheckInNotification.category, action: CheckInNotification.openAction))
        #expect(route.requested)
        route.requested = false
    }
}

/// Settings written for someone, rather than saved by them, still need iOS to be asked.
@MainActor struct AllowNotificationsTests {
    @Test func askingIsExplicitAndHappensOnce() async throws {
        let center = MemoryReminderCenter()
        center.decision = .allowed
        let scheduler = NotificationScheduler(center: center)
        #expect(center.requests == 0)

        try await scheduler.allowNotifications()
        #expect(center.requests == 1)
        #expect(scheduler.access == .allowed)

        // Already answered: asking again would do nothing and must not prompt.
        try await scheduler.allowNotifications()
        #expect(center.requests == 1)
    }

    @Test func aRefusalIsNotAskedAgain() async throws {
        let center = MemoryReminderCenter()
        center.decision = .denied
        let scheduler = NotificationScheduler(center: center)
        try await scheduler.allowNotifications()
        #expect(scheduler.access == .denied)
        try await scheduler.allowNotifications()
        #expect(center.requests == 1)
    }
}

extension CheckInSchedulingTests {
    @Test func ownerUpgradeEnablesEventsOnceAndPreservesQuietHours() async throws {
        let suite = "sleep.upgrade." + UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let prior = ReminderPreferences(quietHours: .init(start: .init(hour: 2, minute: 0),
                                                          end: .init(hour: 6, minute: 0)), checkInsPerDay: 3)
        store.set(try JSONEncoder().encode(prior), forKey: "localReminderPreferences")
        store.set(true, forKey: "checkInsConfigured")
        let upgraded = NotificationScheduler(defaults: store)
        #expect(upgraded.preferences.enabled == Set(EnergyEvent.Kind.allCases))
        #expect(upgraded.preferences.quietHours == prior.quietHours)
        #expect(upgraded.preferences.checkInsPerDay == 3)
        try await upgraded.save(prior)
        #expect(NotificationScheduler(defaults: store).preferences == prior)
    }

    @Test func verifiesBothKindsAgainstSystemQueueAndRetries() async throws {
        let center = MemoryReminderCenter()
        center.discardNewRequests = true
        let scheduler = NotificationScheduler(center: center)
        try await scheduler.save(.init(enabled: [.windDown], checkInsPerDay: 3))
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(scheduler.error != nil)
        #expect(scheduler.upcoming.isEmpty && scheduler.upcomingCheckIns.isEmpty)
        center.discardNewRequests = false
        await scheduler.refresh(snapshot(), paused: false, calendar: calendar)
        #expect(scheduler.error == nil)
        #expect(!scheduler.upcoming.isEmpty && !scheduler.upcomingCheckIns.isEmpty)
    }

    @Test func sleepingRefreshTargetsWakeAndRetriesWhileOpen() {
        #expect(AppEnvironment.nextReminderRefresh(now: now, bedtime: nil, target: 8) == now.addingTimeInterval(86400))
        #expect(AppEnvironment.nextReminderRefresh(now: now, bedtime: now, target: 8) == now.addingTimeInterval(28800))
        let earlier = now.addingTimeInterval(-32400)
        #expect(AppEnvironment.nextReminderRefresh(now: now, bedtime: earlier, target: 8) == now.addingTimeInterval(3600))
    }
}

extension NotificationSchedulerTests {
    @Test func todayCanEndTheCorrectBedtimeAndResumePrompts() async throws {
        let center = MemoryReminderCenter()
        let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(),
                                 reminders: NotificationScheduler(center: center))
        try await env.reminders.save(.init(enabled: [.windDown], checkInsPerDay: 3))
        let dashboard = Dashboard(environment: env)
        let instant = Date.now
        let bed = instant.addingTimeInterval(-8 * 3600)
        _ = try await env.logBedtime(at: bed)
        #expect(env.reminders.paused)
        await #expect(throws: JournalError.changed) {
            try await dashboard.finishBedtime(bed.addingTimeInterval(-60), at: instant, now: instant)
        }
        #expect(try env.manual.openEntry()?.start == bed)
        let wake = instant.addingTimeInterval(-600)
        try await dashboard.finishBedtime(bed, at: wake, now: instant)
        #expect(try env.manual.openEntry() == nil)
        #expect(try env.manual.entries().first?.end == wake)
        #expect(!env.reminders.paused)
        #expect(!center.pendingCheckIns.isEmpty)
    }
}
