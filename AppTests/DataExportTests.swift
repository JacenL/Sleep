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

@MainActor
struct NightlyHistoryTests {
    private let calendar: Calendar = {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = TimeZone(identifier: "America/New_York")!
        return local
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 0, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func table(_ file: ExportFile) -> [[String]] {
        file.text.split(separator: "\r\n").map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
    }

    @Test func missingNapsAndZerosRemainDistinct() {
        let nap = SleepEpisode(fragments: [DateInterval(start: date(5, 2, 13), duration: 1800)],
                               quality: .manual, origins: [.typed])
        let report = NightlyReport(days: [
            SleepDay(day: date(5, 1)),
            SleepDay(day: date(5, 2), naps: [nap]),
            SleepDay(day: date(5, 3), noSleepMarked: true),
            SleepDay(day: date(5, 4), noSleepDetected: true),
        ], calendar: calendar, allowanceMinutes: 0)
        let file = report.csv()
        let rows = table(file)
        #expect(file.name == "sleep-nights-2026-05-01-2026-05-04.csv")
        #expect(file.rows == 4)
        #expect(rows.allSatisfy { $0.count == rows[0].count })
        #expect(rows[1][1] == "Missing" && rows[1][3].isEmpty && rows[1][10].isEmpty)
        #expect(rows[2][1] == "Nap only" && rows[2][3].isEmpty && rows[2][8] == "30" && rows[2][10].isEmpty)
        #expect(rows[3][1] == "Logged zero" && rows[3][3] == "0" && rows[3][4].isEmpty)
        #expect(rows[4][1] == "Estimated zero" && rows[4][10] == "0")
        #expect(report.average == 0 && report.count == 2 && report.estimatedCount == 1)
    }

    @Test func overnightUsesFragmentsAndActualElapsedTime() throws {
        let sleep = SleepEpisode(fragments: [
            DateInterval(start: date(3, 7, 23), end: date(3, 8, 1)),
            DateInterval(start: date(3, 8, 1).addingTimeInterval(900), end: date(3, 8, 7)),
        ], quality: .recorded, origins: [.healthKit])
        let nap = SleepEpisode(fragments: [DateInterval(start: date(3, 8, 14), duration: 1800)],
                               quality: .manual, origins: [.typed])
        let day = SleepDay(day: date(3, 8), mainSleep: [sleep], naps: [nap])
        let report = NightlyReport(days: [day], calendar: calendar, allowanceMinutes: 0)
        let row = try #require(table(report.csv()).last)
        #expect(row[0] == "2026-03-08")
        #expect(row[2] == "6.7500" && row[3] == "405")
        #expect(row[4] == "2026-03-07T23:00:00-05:00" && row[5] == "2026-03-08T07:00:00-04:00")
        #expect(row[6] == "Health" && row[9] == "Manual")
        #expect(row[8] == "30" && row[10] == "435")
        let mean = try #require(report.average)
        #expect(mean == 405.0 * 60)
    }

    @Test func readsYearsBeyondDashboardAndRespectsEdits() async throws {
        let now = date(12, 16, 18)
        let environment = AppEnvironment.preview(.empty)
        let first = date(1, 2, 7, year: 2023)
        let entry = try environment.manual.add(start: first.addingTimeInterval(-28800), end: first)
        let model = NightlyHistory(environment: environment, now: now, calendar: calendar)
        await model.load(now: now)
        #expect(model.report?.nights.count == 30)
        #expect(model.report?.average == nil)
        model.period = .custom
        model.from = first
        model.through = date(1, 2, 10)
        await model.load(now: now)
        let report = try #require(model.report)
        #expect(report.nights.count == 1097)
        #expect(report.count == 1 && report.average == 28800)
        #expect(report.csv().rows == 1097)
        #expect(report.nights.last?.id == date(1, 2))
        try environment.manual.update(entry, start: first.addingTimeInterval(-25200), end: first)
        await model.load(now: now)
        #expect(model.report?.average == 25200)
        #expect(report.average == 28800)
    }

    @Test func allowanceAndMixedSourcesUseTheSameLedgerAsSleep() async throws {
        let now = date(5, 23, 18)
        let fixture = FixtureSleepStore(.irregular, endingOn: now, calendar: calendar)
        let environment = AppEnvironment(container: Persistence.inMemory(), healthKit: nil,
                                         motion: FakeMotionHistoryProvider(), extraStores: [fixture])
        environment.settings().fallAsleepMinutes = 15
        let model = NightlyHistory(environment: environment, now: now, calendar: calendar)
        for (period, length) in [(NightlyHistory.Period.week, 7), (.month, 30), (.quarter, 90), (.year, 365)] {
            model.period = period
            await model.load(now: now)
            let report = try #require(model.report)
            #expect(report.nights.count == length)
            #expect(report.nights.last?.duration == 8.25 * 3600)
            #expect(report.nights.last?.estimated == true)
            #expect(report.count == min(28, length))
            let comparison = try await environment.combined.history(days: 7, endingAt: now, calendar: calendar,
                                                                    fallAsleepAllowance: 900)
            #expect(report.nights.suffix(7).map(\.day) == comparison.days)
        }
    }

    @Test func aBreakAcrossMidnightCannotMoveSleepIntoAnEarlierExport() async throws {
        let environment = AppEnvironment.preview(.empty)
        let midnight = date(5, 5)
        let now = date(5, 6, 12)
        try environment.manual.add(start: date(5, 4, 22), end: midnight.addingTimeInterval(-300))
        try environment.manual.add(start: midnight.addingTimeInterval(300), end: date(5, 5, 7))
        let model = NightlyHistory(environment: environment, now: now, calendar: calendar)
        model.period = .custom
        model.from = date(5, 4)
        model.through = date(5, 4)
        await model.load(now: now)
        let earlier = try #require(model.report)
        #expect(earlier.count == 0 && earlier.nights.count == 1)
        #expect(table(earlier.csv())[1][1] == "Missing")
        model.through = midnight
        await model.load(now: now)
        let both = try #require(model.report)
        #expect(both.nights.first?.duration == nil)
        #expect(both.count == 1)
        #expect(table(both.csv())[2][3] == "530")
    }

    @Test func repeatedHourAndLeapDaySurviveAnAnnualExport() async throws {
        let environment = AppEnvironment.preview(.empty)
        let now = date(11, 3, 16, year: 2024)
        try environment.manual.add(start: date(11, 2, 23, year: 2024), end: date(11, 3, 7, year: 2024))
        let model = NightlyHistory(environment: environment, now: now, calendar: calendar)
        model.period = .year
        await model.load(now: now)
        let report = try #require(model.report)
        let rows = table(report.csv())
        #expect(report.nights.count == 366)
        #expect(Set(rows.dropFirst().map { $0[0] }).count == 366)
        #expect(rows.contains { $0[0] == "2024-02-29" })
        let wake = try #require(rows.last)
        #expect(wake[2] == "9.0000" && wake[3] == "540")
        #expect(wake[4].hasSuffix("-04:00") && wake[5].hasSuffix("-05:00"))
    }

    @Test func sourceFailureIsVisibleInFileAndReport() async throws {
        final class Failed: SleepStore {
            func records(in interval: DateInterval) async throws -> SleepRecords { throw CocoaError(.fileReadUnknown) }
        }
        let environment = AppEnvironment(container: Persistence.inMemory(), healthKit: nil,
                                         motion: FakeMotionHistoryProvider(), extraStores: [Failed()])
        let now = date(5, 23, 18)
        try environment.manual.add(start: date(5, 22, 23), end: date(5, 23, 7))
        let model = NightlyHistory(environment: environment, calendar: calendar)
        await model.load(now: now)
        let report = try #require(model.report)
        #expect(report.incomplete && report.count == 1)
        #expect(table(report.csv()).last?.last == "partial")
    }
}
