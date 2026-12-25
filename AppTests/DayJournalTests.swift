import Foundation
import SleepScience
import SwiftData
import Testing
@testable import Sleep

@MainActor
struct DayJournalTests {
    private let env = AppEnvironment.preview(.empty)
    private let calendar = Calendar.current
    private var wake: Date { calendar.date(from: DateComponents(year: 2036, month: 3, day: 9, hour: 15))! }

    private func notes() throws -> [JournalRecord] {
        try env.container.mainContext.fetch(FetchDescriptor<JournalRecord>())
    }

    @Test func quickFormsOpenWithoutWritingAnything() async throws {
        defer { QuickEntry.shared.pending = nil }
        _ = try await OpenCaffeineForm().perform()
        #expect(QuickEntry.shared.pending == .caffeine)
        _ = try await OpenNapForm().perform()
        #expect(QuickEntry.shared.pending == .nap)
        _ = try await OpenRatingForm().perform()
        #expect(QuickEntry.shared.pending == .rating)
    }

    @Test func contextNotesStayEditable() throws {
        for kind in DayEventKind.context {
            let id = try env.logEvent(kind, at: wake, now: wake)
            #expect(try notes().first?.content == .activity(kind, at: wake))
            try env.deleteNote(id)
        }
        #expect(try notes().isEmpty)
    }

    @Test func caffeineDoseIsOptionalEditableAndExported() throws {
        let id = try env.logEvent(.caffeine, at: wake, now: wake)
        #expect(try notes().first?.caffeineMG == nil)
        let edited = try env.logEvent(.caffeine, at: wake, caffeineMG: 97, replacing: id, now: wake)
        #expect(try notes().first?.caffeineMG == 97)
        #expect(try env.exportFiles().first { $0.name == "day-log.csv" }?.table.last?.last == "97")
        for bad in [0, -1] {
            #expect(throws: JournalError.invalidDose) {
                try env.logEvent(.caffeine, at: wake, caffeineMG: bad, replacing: edited, now: wake)
            }
        }
        #expect(throws: JournalError.invalidDose) {
            try env.logEvent(.meal, at: wake, caffeineMG: 97, replacing: edited, now: wake)
        }
        var draft = ActivityDraft(editing: edited, kind: .caffeine, time: wake, dose: 97)
        #expect(draft.dose == 97)
        draft.kind = .meal
        #expect(draft.dose == nil)
        try env.logEvent(.meal, at: wake, replacing: edited, now: wake)
        #expect(try notes().count == 1)
        #expect(try notes().first?.caffeineMG == nil)
    }

    @Test func lengthOnlyStaysOutOfTheLedgerUntilPlaced() async throws {
        let bed = wake.addingTimeInterval(-15 * 3600)
        try env.manual.add(start: bed, end: bed.addingTimeInterval(7 * 3600))
        let dashboard = Dashboard(environment: env)
        await dashboard.refresh(now: wake)
        let before = try #require(dashboard.snapshot)
        var draft = NapDraft(now: wake)
        draft.minutes = 27
        try await env.saveNap(draft, now: wake)
        await dashboard.refresh(now: wake)
        let after = try #require(dashboard.snapshot)
        #expect(before.days == after.days)
        #expect(before.forecast?.curve == after.forecast?.curve)
        let note = try #require(try notes().first)
        #expect(note.minutes == 27)
        #expect(try env.exportFiles().last?.table.last?.prefix(3) == ["2036-03-09", "nap", "27"])

        var edit = NapDraft(editing: note.id, minutes: 27, day: note.key, now: wake)
        edit.timing = .now
        #expect(try await env.saveNap(edit, now: wake) == .sleep(DateInterval(start: wake.addingTimeInterval(-27 * 60), end: wake)))
        #expect(try notes().isEmpty)
        await dashboard.refresh(now: wake)
        let updated = try #require(dashboard.snapshot)
        #expect(updated.days.last?.naps.first?.asleepDuration == TimeInterval(27 * 60))
        #expect(updated.forecast?.curve != before.forecast?.curve)
        #expect(try env.manual.entries().count == 2)
    }

    @Test func refusalPreservesTheNoteEvenWithAnOpenBedtime() async throws {
        var draft = NapDraft(now: wake)
        draft.minutes = 18
        try await env.saveNap(draft, now: wake)
        let original = try #require(try notes().first)
        let end = wake.addingTimeInterval(-25 * 60)
        try env.manual.add(start: end.addingTimeInterval(-600), end: end)
        try env.manual.logBedtime(at: wake)
        var edit = NapDraft(editing: original.id, minutes: 18, day: original.key, now: wake)
        edit.timing = .now
        let other = DateInterval(start: end.addingTimeInterval(-600), end: end)
        await #expect(throws: JournalError.nearby(other, .typed)) { try await env.saveNap(edit, now: wake) }
        #expect(try env.manual.openEntry()?.start == wake)
        #expect(try notes().first?.id == original.id)
        #expect(try env.manual.entries().count == 2)
        try await env.eraseAll(now: wake)
        #expect(try notes().isEmpty)
    }

    @Test func boundaryAndClockChecks() async throws {
        var draft = NapDraft(now: wake)
        draft.timing = .earlier
        for invalid in [0, -20, 180, Int.max] {
            draft.minutes = invalid
            #expect(draft.problem(now: wake) == .duration)
        }
        draft.minutes = 10
        draft.wake = wake.addingTimeInterval(1)
        #expect(draft.problem(now: wake) == .future)
        for hour in [9, 10, 19, 20] {
            let end = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: wake)!
            draft.wake = end
            #expect(draft.problem(now: end) == (hour == 10 || hour == 19 ? nil : .outsideWindow))
        }
        draft.wake = wake
        try env.manual.markNoSleep(nightEndingOn: wake)
        try await env.saveNap(draft, now: wake)
        #expect(try env.manual.noSleepDays() == [calendar.startOfDay(for: wake)])
        let saved = DateInterval(start: wake.addingTimeInterval(-600), end: wake)
        await #expect(throws: JournalError.nearby(saved, .typed)) { try await env.saveNap(draft, now: wake) }
        #expect(try env.manual.entries().count == 1)
    }
}

extension DayJournalTests {
    @Test func activitiesAreLocalEditableAndSeparateFromSleep() async throws {
        try env.logEvent(.meal, at: wake, now: wake)
        let original = try #require(try notes().first)
        let id = original.id
        try env.logEvent(.lightMeal, at: wake.addingTimeInterval(-3600), replacing: id, now: wake)
        #expect(try notes().count == 1)
        #expect(try notes().first?.content == .activity(.lightMeal, at: wake.addingTimeInterval(-3600)))
        #expect(throws: JournalError.missing) { try env.deleteNote(id) }
        #expect(throws: JournalError.future) { try env.logEvent(.caffeine, at: wake.addingTimeInterval(1), now: wake) }
        try env.logEvent(.caffeine, at: wake, now: wake)
        let file = try #require(try env.exportFiles().last)
        #expect(file.rows == 2)
        #expect(file.table.allSatisfy { $0.count == 5 })
        #expect(file.table.first?.last == "caffeine_mg")
        #expect(file.table.dropFirst().allSatisfy { $0.last == "" })
        #expect(try env.manual.entries().isEmpty)
        try await env.eraseAll()
        #expect(try notes().isEmpty)
    }

    @Test func workoutsAreOptInAndFilteredByLocalEndDay() async throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let day = cal.date(from: DateComponents(year: 2036, month: 3, day: 9))!
        let end = cal.startOfDay(offsetBy: 1, from: day)
        #expect(end.timeIntervalSince(day) == 23 * 3600)
        let source = MemoryWorkouts()
        let log = WorkoutLog(source: source)
        let app = AppEnvironment(container: Persistence.inMemory(), healthKit: nil,
                                 motion: FakeMotionHistoryProvider(), workouts: log)
        source.entries = [day, end, end.addingTimeInterval(-60)].map {
            Workout(id: UUID(), start: $0.addingTimeInterval(-1800), end: $0, activity: "Run")
        }
        await log.load(day: day, now: end, calendar: cal)
        #expect(source.requests == 0 && source.reads == 0)
        await log.enable()
        await log.load(day: day, now: end, calendar: cal)
        #expect(source.requests == 1 && source.reads == 1)
        // The earlier end first here, since the view sorts them. A workout ending at midnight belongs to the next day.
        #expect(log.entries == [source.entries[0], source.entries[2]])
        #expect(try app.exportFiles().allSatisfy { $0.rows == 0 })
        try await app.eraseAll()
        #expect(!log.enabled && log.entries.isEmpty)
    }
}
