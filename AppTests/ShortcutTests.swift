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
}
