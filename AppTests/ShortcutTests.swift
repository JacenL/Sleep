import Foundation
import SleepScience
import Testing
@testable import Sleep

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
}()

private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

@MainActor
struct ShortcutTests {
    private final class Count: @unchecked Sendable { var value = 0 }

    @Test func bothActionsRecordRefreshRemindersAndTellTheScreens() async throws {
        let center = MemoryReminderCenter()
        let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(),
                                 reminders: NotificationScheduler(center: center))
        try env.saveWakePreferences(.init(fixedWake: ClockTime(hour: 7, minute: 0)))
        try await env.reminders.save(.init(enabled: [.windDown]))
        let posts = Count()
        let token = NotificationCenter.default.addObserver(forName: .sleepDataChanged, object: nil, queue: nil) { _ in posts.value += 1 }
        defer { NotificationCenter.default.removeObserver(token) }

        let bedtime = Date.now.addingTimeInterval(-8 * 3600)
        #expect(try await env.logBedtime(at: bedtime) == .started)
        #expect(try env.manual.openEntry()?.start == bedtime)
        #expect(env.reminders.paused && center.pending.isEmpty)
        let afterBedtime = posts.value
        #expect(afterBedtime >= 1)

        #expect(try await env.logWakeUp() == .logged)
        #expect(try env.manual.openEntry() == nil)
        #expect(try env.manual.entries().map(\.origin) == [.automation])
        #expect(!env.reminders.paused && !center.pending.isEmpty)
        #expect(posts.value > afterBedtime)
    }

    @Test func aWakeUpAloneRecordsNothing() async throws {
        let env = AppEnvironment.preview(.empty)
        #expect(try await env.logWakeUp() == .ignoredNoOpenBedtime)
        #expect(try env.manual.entries().isEmpty)
    }

    // The next three lose a night today. A short entry ending outside 10:00-20:00 is not a nap (SCIENCE.md section 3,
    // rule 6), so it replaces the detected night of its date. What should replace it is the owner's decision.

    /// A night motion found, then a bedtime that evening with a wake-up two minutes later.
    @Test func aMisfiredWakeUpKeepsLastNight() throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { calendar })
        let found = DateInterval(start: date(5, 8, 23), end: date(5, 9, 7))
        try store.store(.night(found), nightEndingOn: date(5, 9, 0), final: true, now: date(5, 9, 15))
        try store.logBedtime(at: date(5, 9, 22, 50))
        try store.logWakeUp(at: date(5, 9, 22, 52))
        let kept = try store.entries().contains { $0.interval == found }
        withKnownIssue("A two-minute entry replaces the detected night") { #expect(kept) }
    }

    @Test func aMisfireAfterMidnightLeavesTheNightToMotion() throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { calendar })
        try store.logBedtime(at: date(5, 9, 0, 10))
        try store.logWakeUp(at: date(5, 9, 0, 12))
        let settled = try store.hasHandRecord(nightEndingOn: date(5, 9, 0))
        withKnownIssue("A two-minute entry stops detection for the night") { #expect(!settled) }
    }

    @Test func aTypedEveningNapKeepsLastNight() throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { calendar })
        let found = DateInterval(start: date(5, 8, 23), end: date(5, 9, 7))
        try store.store(.night(found), nightEndingOn: date(5, 9, 0), final: true, now: date(5, 9, 15))
        try store.add(start: date(5, 9, 20, 30), end: date(5, 9, 21, 15))
        let kept = try store.entries().contains { $0.interval == found }
        withKnownIssue("An evening nap replaces the detected night") { #expect(kept) }
    }
}
