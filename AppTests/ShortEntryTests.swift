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
private final class Health: SleepStore {
    let samples: [SleepSample]
    init(_ samples: [SleepSample]) { self.samples = samples }
    func records(in interval: DateInterval) async throws -> SleepRecords { SleepRecords(samples: samples) }
}

/// Typed sleep under 3 hours replaces a detected night only where the two overlap. Logged sleep that short never does
/// (SCIENCE.md section 3.1, "Short entries").
@MainActor
struct ShortEntryTests {
    private let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { calendar })
    private let provider = FakeMotionHistoryProvider()
    private let found = DateInterval(start: date(5, 8, 23), end: date(5, 9, 7))

    /// Every night from 23:00 to 07:00 through May 9, unless `last` gives other records from the evening of May 8 on.
    private func history(last: [MotionRecord]? = nil) -> [MotionRecord] {
        let nights = (1...(last == nil ? 8 : 7)).flatMap {
            [MotionRecord(start: date(5, $0, 23), isStill: true), MotionRecord(start: date(5, $0 + 1, 7), isStill: false)]
        }
        return [MotionRecord(start: date(5, 1, 8), isStill: false)] + nights + (last ?? [])
    }

    private func detect(at now: Date, health: [SleepSample] = []) async throws {
        try await NightDetectionService(provider: provider, manualStore: store, combined: combined(health))
            .run(now: now, calendar: calendar)
    }

    private func combined(_ health: [SleepSample] = []) -> CombinedSleepStore {
        CombinedSleepStore([store, Health(health)])
    }

    private func may9(at now: Date = date(5, 9, 23, 30)) async throws -> SleepDay {
        try #require(try await combined().history(days: 1, endingAt: now, calendar: calendar).days.first)
    }

    private func detected() throws -> [DateInterval] {
        try store.entries().filter { $0.origin == .motionDetected && $0.end.map(calendar.startOfDay) == date(5, 9, 0) }
            .compactMap(\.interval)
    }

    private func tapBoth(_ bedtime: Date, _ wake: Date) throws {
        try store.logBedtime(at: bedtime)
        #expect(try store.logWakeUp(at: wake) == .logged)
    }

    // MARK: Kept and counted together

    @Test func anEveningMisfireAddsTwoMinutesAndKeepsLastNight() async throws {
        provider.history = history()
        try await detect(at: date(5, 9, 15))
        try tapBoth(date(5, 9, 22, 50), date(5, 9, 22, 52))
        try await detect(at: date(5, 9, 22, 55))
        #expect(try detected() == [found])
        #expect(try await may9().totalSleep == found.duration + 120)
    }

    @Test func aMisfireAfterMidnightLeavesTheNightToMotion() async throws {
        provider.history = history(last: [MotionRecord(start: date(5, 9, 0, 20), isStill: true),
                                          MotionRecord(start: date(5, 9, 7), isStill: false)])
        try tapBoth(date(5, 9, 0, 10), date(5, 9, 0, 12))
        #expect(try !store.hasHandRecord(nightEndingOn: date(5, 9, 0)))
        try await detect(at: date(5, 9, 15))
        #expect(try detected() == [DateInterval(start: date(5, 9, 0, 20), end: date(5, 9, 7))])
        #expect(try await may9().totalSleep == 6 * 3600 + 42 * 60)
    }

    @Test func aTypedEveningNapKeepsLastNight() async throws {
        provider.history = history()
        try await detect(at: date(5, 9, 15))
        let nap = try store.add(start: date(5, 9, 20, 30), end: date(5, 9, 21, 15))
        try await detect(at: date(5, 9, 21, 30))
        #expect(try detected() == [found])
        #expect(try await may9().totalSleep == found.duration + 45 * 60)
        try store.delete(nap)
        #expect(try await may9().totalSleep == found.duration)
    }

    /// Too old for the phone's motion history, so nothing could bring the night back.
    @Test func anOldNightIsKeptWithoutMotionAccess() throws {
        provider.authorization = .denied
        try store.store(.night(found), nightEndingOn: date(5, 9, 0), final: true, now: date(5, 9, 15))
        try store.add(start: date(5, 9, 8), end: date(5, 9, 9, 30), now: date(6, 9, 12))
        #expect(try detected() == [found])
    }

    // MARK: Replaced

    @Test func aShortEntryInsideTheNightReplacesItUntilItIsDeleted() async throws {
        provider.history = history()
        try await detect(at: date(5, 9, 15))
        let entry = try store.add(start: date(5, 9, 4), end: date(5, 9, 6))
        #expect(try detected().isEmpty)
        for hour in [16, 17] {
            try await detect(at: date(5, 9, hour))
            #expect(try detected().isEmpty)
        }
        #expect(try await may9().totalSleep == 2 * 3600)
        try store.delete(entry)
        try await detect(at: date(5, 9, 18))
        #expect(try detected() == [found])
    }

    @Test func threeHoursReplaceTheNightWithoutOverlap() async throws {
        provider.history = history()
        try await detect(at: date(5, 9, 15))
        let entry = try store.add(start: date(5, 9, 18, 30), end: date(5, 9, 21, 30))
        #expect(try detected().isEmpty)
        try await detect(at: date(5, 9, 22))
        #expect(try detected().isEmpty)
        // One minute less is a short entry, so the night comes back beside it.
        try store.update(entry, start: date(5, 9, 18, 31), end: date(5, 9, 21, 30))
        try await detect(at: date(5, 9, 22, 5))
        #expect(try detected() == [found])
    }

    /// Entries less than 30 minutes apart are one sleep (rule 3).
    @Test func twoShortEntriesThatJoinCountTogether() async throws {
        provider.history = history()
        try await detect(at: date(5, 9, 15))
        try store.add(start: date(5, 9, 18), end: date(5, 9, 19, 45))
        #expect(try detected() == [found])
        try store.add(start: date(5, 9, 20), end: date(5, 9, 21, 45))
        #expect(try detected().isEmpty)
    }

    // MARK: "No sleep"

    @Test func aDetectedZeroReturnsWhenTheShortEntryGoes() async throws {
        provider.history = history(last: [])
        try await detect(at: date(5, 9, 15))
        #expect(try await may9().noSleepDetected)
        let doze = try store.add(start: date(5, 9, 20, 30), end: date(5, 9, 21, 15))
        try await detect(at: date(5, 9, 21, 30))
        let day = try await may9()
        #expect(!day.noSleepMarked && day.totalSleep == 45 * 60)
        try store.delete(doze)
        #expect(try await may9().noSleepDetected)
    }

    /// The phone lay still all night, the user said they were up, then typed an evening doze.
    @Test func motionDoesNotFillANightTheUserSaidTheyDidNotSleep() async throws {
        provider.history = history()
        try await detect(at: date(5, 9, 15))
        try store.delete(try #require(try store.entries().first { $0.interval == found }))
        try store.markNoSleep(nightEndingOn: date(5, 9, 0))
        try store.add(start: date(5, 9, 20, 30), end: date(5, 9, 21, 15))
        try await detect(at: date(5, 9, 21, 30))
        #expect(try detected().isEmpty)
        #expect(try await may9().totalSleep == 45 * 60)
    }

    @Test func motionDoesNotFillANightMarkedBeforeItWasDetected() async throws {
        provider.history = history()
        try store.markNoSleep(nightEndingOn: date(5, 9, 0))
        try store.add(start: date(5, 9, 20, 30), end: date(5, 9, 21, 15))
        try await detect(at: date(5, 9, 21, 30))
        #expect(try detected().isEmpty)
    }

    // MARK: Other sources

    /// iOS can write time in bed from its sleep schedule. It starts minutes after the misfire, so the two would join.
    @Test func healthTimeInBedDoesNotTurnAMisfireIntoANight() async throws {
        provider.history = history(last: [MotionRecord(start: date(5, 9, 0, 20), isStill: true),
                                          MotionRecord(start: date(5, 9, 7), isStill: false)])
        try tapBoth(date(5, 9, 0, 10), date(5, 9, 0, 12))
        let inBed = SleepSample(start: date(5, 9, 0, 15), end: date(5, 9, 7, 10), kind: .inBed, source: "iPhone")
        try await detect(at: date(5, 9, 15), health: [inBed])
        #expect(try detected() == [DateInterval(start: date(5, 9, 0, 20), end: date(5, 9, 7))])
    }

    @Test func anOpenBedtimeSurvivesANightItCouldNotSet() async throws {
        provider.history = history()
        try store.add(start: date(5, 9, 5), end: date(5, 9, 6))
        try store.logBedtime(at: date(5, 8, 23, 30))
        try await detect(at: date(5, 9, 8))
        #expect(try detected().isEmpty)
        #expect(try store.openEntry() != nil)
    }

    /// The phone lay still on a desk from 22:30, so the stretch motion finds runs across the misfire.
    @Test func aMisfireInsideTheStillStretchAddsNothing() async throws {
        provider.history = history(last: [MotionRecord(start: date(5, 8, 22, 30), isStill: true),
                                          MotionRecord(start: date(5, 9, 0, 8), isStill: false),
                                          MotionRecord(start: date(5, 9, 0, 14), isStill: true),
                                          MotionRecord(start: date(5, 9, 7), isStill: false)])
        try tapBoth(date(5, 9, 0, 10), date(5, 9, 0, 12))
        try await detect(at: date(5, 9, 15))
        #expect(try detected() == [DateInterval(start: date(5, 8, 22, 30), end: date(5, 9, 7))])
        #expect(try await may9().totalSleep == 8.5 * 3600)
    }

    @Test func aShortLoggedSleepInsideAStoredNightIsCountedOnce() async throws {
        provider.history = history()
        try await detect(at: date(5, 9, 15))
        // Written through the store's own calls, as if the taps had arrived late.
        try tapBoth(date(5, 9, 6), date(5, 9, 8))
        try await detect(at: date(5, 9, 16))
        #expect(try detected() == [found])
        #expect(try await may9().totalSleep == 9 * 3600)
        // Typing the same times is a statement about the night, so it does replace it.
        let logged = try #require(try store.entries().first { $0.origin == .automation })
        try store.update(logged, start: date(5, 9, 6), end: date(5, 9, 8))
        #expect(try detected().isEmpty)
        #expect(try await may9().totalSleep == 2 * 3600)
    }
}
