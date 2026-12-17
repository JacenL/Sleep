import Foundation
import SleepScience
import SwiftData
import Testing
@testable import Sleep

/// Invented records only.
@MainActor
struct DataExportTests {
    private let calendar = Calendar.current
    private func rows(_ environment: AppEnvironment, _ name: String) throws -> [[String]] {
        let file = try #require(try environment.exportFiles().first { $0.name == name })
        let lines = file.text.split(separator: "\r\n", omittingEmptySubsequences: true)
        #expect(lines.count == file.rows + 1)
        return lines.map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
    }

    @Test func sleepLogRoundTripsInstantsAndZeros() throws {
        let environment = AppEnvironment.preview(.empty)
        let end = Date(timeIntervalSince1970: 1_780_000_000)
        let start = end.addingTimeInterval(-8 * 3600)
        try environment.manual.add(start: start, end: end)
        let zero = calendar.startOfDay(offsetBy: 3, from: end)
        try environment.manual.markNoSleep(nightEndingOn: zero)

        let log = try rows(environment, "sleep-log.csv")
        #expect(log.count == 3)
        #expect(log.allSatisfy { $0.count == log[0].count })
        let parser = ISO8601DateFormatter()
        #expect(parser.date(from: log[1][2]) == start)
        #expect(parser.date(from: log[1][3]) == end)
        #expect(log[1][4] == "typed")
        // A zero has a date and no invented times.
        #expect(log[2][0] == "noSleep")
        #expect(log[2][2].isEmpty && log[2][3].isEmpty)
    }

    @Test func everyFileHasAStableWidth() throws {
        let environment = AppEnvironment.previewWithCheckIns()
        let comparison = TrackingCheck(day: .now, calendar: calendar, diary: nil,
                                       standard: .undecided, longerGap: .noSleep(provisional: false))
        environment.container.mainContext.insert(comparison)
        try environment.container.mainContext.save()
        for name in ["sleep-log.csv", "alertness-check-ins.csv", "phone-comparisons.csv"] {
            let table = try rows(environment, name)
            #expect(table.allSatisfy { $0.count == table[0].count })
        }
        #expect(try rows(environment, "alertness-check-ins.csv").count > 1)
        // Missing and zero are different outcomes and must stay so.
        let night = try rows(environment, "phone-comparisons.csv")[1]
        #expect(night[2] == "noSleep")
        #expect(night[5] == "missing")
        #expect(night[8] == "noSleep")
    }

    @Test func quotesFieldsThatWouldBreakARow() {
        #expect(ExportFile.field("plain") == "plain")
        #expect(ExportFile.field("a,b") == "\"a,b\"")
        #expect(ExportFile.field("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(ExportFile.field("one\r\ntwo") == "\"one\r\ntwo\"")
    }

    @Test func erasingIsNotUndoneByMotionHistory() async throws {
        let motion = FakeMotionHistoryProvider.sampleWeek(endingAt: .now, calendar: calendar)
        let center = MemoryReminderCenter()
        let environment = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion,
                                         reminders: NotificationScheduler(center: center))
        try await environment.runDetection()
        #expect(try !environment.manual.entries().isEmpty)
        environment.settings().sleepNeedHours = 9
        try environment.saveWakePreferences(.init(fixedWake: ClockTime(hour: 6, minute: 0)))
        environment.container.mainContext.insert(AlertnessCheck(date: .now, calendar: calendar, rating: 4, reading: nil, plan: nil))
        try await environment.reminders.save(ReminderPreferences(enabled: [.windDown]))

        try await environment.eraseAll()
        #expect(try environment.exportFiles().allSatisfy { $0.rows == 0 })
        #expect(environment.settings().sleepNeedHours == DisplayConventions.defaultSleepNeedHours)
        #expect(try environment.wakePreferences() == SleepPlan.Preferences())
        #expect(!environment.reminders.enabled)
        #expect(center.pending.isEmpty)

        // The same week of motion history is still on the phone.
        try await environment.runDetection()
        #expect(try environment.exportFiles().allSatisfy { $0.rows == 0 })
        // The user can still enter one of those nights by hand.
        let wake = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: calendar.startOfDay(offsetBy: -2, from: .now))!
        try environment.manual.add(start: wake.addingTimeInterval(-8 * 3600), end: wake)
        #expect(try environment.manual.entries().count == 1)
    }

    @Test func trackingResumesWithTheNextNight() async throws {
        let environment = AppEnvironment.preview(.empty)
        try await environment.eraseAll()
        #expect(try environment.manual.isDetectionSuppressed(nightEndingOn: .now))
        #expect(try !environment.manual.isDetectionSuppressed(nightEndingOn: calendar.startOfDay(offsetBy: 1, from: .now)))
    }
}
