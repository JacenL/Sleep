import Foundation
import SwiftData
import Testing
import SleepScience
@testable import Sleep

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    return calendar
}()

private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

private func day(_ month: Int, _ day: Int) -> Date { calendar.startOfDay(for: date(month, day, 12)) }

@MainActor
private func makeStore(_ container: ModelContainer = Persistence.inMemory()) -> ManualSleepStore {
    ManualSleepStore(container: container, calendar: { calendar })
}

/// A fixed set of HealthKit-shaped samples, standing in for `HealthKitSleepStore`.
@MainActor
private final class StubStore: SleepStore {
    let stored: SleepRecords
    init(_ samples: [SleepSample]) { stored = SleepRecords(samples: samples) }
    func records(in interval: DateInterval) async throws -> SleepRecords { stored }
}

@MainActor
struct CombinedStoreTests {
    @Test func typedEntryOverridesHealthKitForOverlappingTime() async throws {
        let manual = makeStore()
        try manual.add(start: date(5, 1, 23), end: date(5, 2, 6))
        let health = StubStore([
            SleepSample(start: date(5, 1, 22), end: date(5, 2, 7), kind: .asleep, source: "app"),
            SleepSample(start: date(5, 2, 2), end: date(5, 2, 3), kind: .awake, source: "app"),
        ])
        let history = try await CombinedSleepStore([manual, health])
            .history(days: 1, endingAt: date(5, 2, 12), calendar: calendar)
        #expect(history.days[0].mainSleep.count == 1)
        // HealthKit's awake hour lies inside the typed entry, so it is overridden: 22:00–07:00, all asleep.
        #expect(history.days[0].totalSleep == 9 * 3600)
        #expect(history.days[0].mainSleep[0].origins == [.healthKit, .typed])
    }

    @Test func noSleepMarkDropsHealthKitNightButKeepsNap() async throws {
        let manual = makeStore()
        try manual.markNoSleep(nightEndingOn: day(5, 2))
        let health = StubStore([
            SleepSample(start: date(5, 1, 23), end: date(5, 2, 7), kind: .inBed, source: "app"),
            SleepSample(start: date(5, 2, 14), end: date(5, 2, 15), kind: .asleep, source: "app"),
        ])
        let history = try await CombinedSleepStore([manual, health])
            .history(days: 1, endingAt: date(5, 2, 20), calendar: calendar)
        let today = history.days[0]
        #expect(today.noSleepMarked)
        #expect(today.mainSleep.isEmpty)
        #expect(today.naps.count == 1)
    }

    @Test func aFailingStoreDoesNotHideTheOthers() async throws {
        final class Failing: SleepStore {
            struct Failure: Error {}
            func records(in interval: DateInterval) async throws -> SleepRecords { throw Failure() }
        }
        let manual = makeStore()
        try manual.add(start: date(5, 1, 23), end: date(5, 2, 7))
        let history = try await CombinedSleepStore([Failing(), manual])
            .history(days: 1, endingAt: date(5, 2, 12), calendar: calendar)
        #expect(history.days[0].totalSleep == 8 * 3600)
    }
}

@MainActor
struct FixtureTests {
    private func days(_ fixture: FixtureSleepStore.History) async throws -> [SleepDay] {
        let store = FixtureSleepStore(fixture, days: 28, endingOn: day(5, 28), calendar: calendar)
        return try await CombinedSleepStore([store]).history(days: 21, endingAt: date(5, 28, 12), calendar: calendar).days
    }

    @Test func regularSleeperSleepsEightHoursEveryNight() async throws {
        let days = try await days(.regular)
        #expect(days.allSatisfy { $0.totalSleep == 8 * 3600 && $0.mainSleep.count == 1 })
    }

    @Test func shortSleeperSleepsFiveAndAHalfHours() async throws {
        #expect(try await days(.short).allSatisfy { $0.totalSleep == 5.5 * 3600 })
    }

    @Test func irregularHasVaryingNightsAnAllNighterNapsAndEstimatedNights() async throws {
        let days = try await days(.irregular)
        #expect(Set(days.map(\.totalSleep)).count > 4)
        #expect(days.filter(\.noSleepMarked).count == 1)
        #expect(days.contains { !$0.naps.isEmpty && !$0.mainSleep.isEmpty })
        #expect(days.contains { $0.containsEstimatedSleep })
        let schedule = HabitualSchedule.from(days: days, through: day(5, 28), calendar: calendar)
        #expect(!schedule.isDefault)
    }

    @Test func sparseHasAboutOneNightInThree() async throws {
        let withNights = try await days(.sparse).filter(\.hasNightData).count
        #expect(withNights == 7)
        let ledger = DebtLedger.compute(days: try await days(.sparse), today: day(5, 28), sleepNeedHours: 8,
                                        calendar: calendar)
        #expect(ledger.confidence == .low)
    }

    @Test func emptyHasNothing() async throws {
        #expect(try await days(.empty).allSatisfy { !$0.hasData })
    }
}

@MainActor
struct BedtimeLoggingTests {
    @Test func bedtimeThenWakeUpLogsTimeInBed() async throws {
        let store = makeStore()
        #expect(try store.logBedtime(at: date(5, 1, 23)) == .started)
        #expect(try store.logWakeUp(at: date(5, 2, 7)) == .logged)
        let records = try store.currentRecords(in: DateInterval(start: date(5, 1, 0), end: date(5, 3, 0)))
        #expect(records.samples.count == 1)
        #expect(records.samples[0].origin == .automation)
        #expect(records.samples[0].kind == .inBed)
    }

    @Test func secondBedtimeReplacesTheOpenOne() async throws {
        let store = makeStore()
        try store.logBedtime(at: date(5, 1, 22))
        #expect(try store.logBedtime(at: date(5, 1, 23, 30)) == .replacedOpenBedtime)
        #expect(try store.entries().count == 1)
        #expect(try store.openEntry()?.start == date(5, 1, 23, 30))
    }

    @Test func wakeUpWithoutBedtimeIsIgnored() async throws {
        let store = makeStore()
        #expect(try store.logWakeUp(at: date(5, 2, 7)) == .ignoredNoOpenBedtime)
        #expect(try store.entries().isEmpty)
        // A second wake-up after a completed night is also a misfire.
        try store.logBedtime(at: date(5, 2, 23))
        try store.logWakeUp(at: date(5, 3, 7))
        #expect(try store.logWakeUp(at: date(5, 3, 7, 5)) == .ignoredNoOpenBedtime)
        #expect(try store.entries().count == 1)
    }

    @Test func implausiblyLongEpisodeIsDiscarded() async throws {
        let store = makeStore()
        try store.logBedtime(at: date(5, 1, 23))
        #expect(try store.logWakeUp(at: date(5, 2, 17)) == .discardedTooLong)
        #expect(try store.entries().isEmpty)
    }

    @Test func staleOpenBedtimeIsDiscardedBeforeANewOne() async throws {
        let store = makeStore()
        try store.logBedtime(at: date(5, 1, 23))
        #expect(try store.logBedtime(at: date(5, 2, 23)) == .started)
        #expect(try store.entries().count == 1)
        #expect(try store.openEntry()?.start == date(5, 2, 23))
    }

    @Test func editingAnEntryMakesItTyped() async throws {
        let store = makeStore()
        try store.logBedtime(at: date(5, 1, 23))
        try store.logWakeUp(at: date(5, 2, 7))
        let entry = try #require(try store.entries().first)
        try store.update(entry, start: date(5, 1, 23, 30), end: date(5, 2, 7))
        #expect(entry.origin == .typed)
        #expect(entry.status == .complete)
    }

    @Test func recordingMainSleepClearsAnEarlierNoSleepMarkButANapDoesNot() async throws {
        let store = makeStore()
        try store.markNoSleep(nightEndingOn: day(5, 2))
        try store.add(start: date(5, 2, 13), end: date(5, 2, 14))
        #expect(try store.noSleepDays() == [day(5, 2)])
        try store.add(start: date(5, 2, 1), end: date(5, 2, 6))
        #expect(try store.noSleepDays().isEmpty)
    }
}

@MainActor
struct NightDetectionTests {
    /// Moving by day, still 23:00–08:00 each night, for the week before `now` on 9 May.
    private func week(skippingNight skipped: Int? = nil) -> [MotionRecord] {
        var records: [MotionRecord] = []
        for d in 1...9 {
            records.append(MotionRecord(start: date(5, d, 8), isStill: false))
            if d != skipped { records.append(MotionRecord(start: date(5, d, 23), isStill: true)) }
        }
        return records.filter { $0.start < date(5, 9, 15) }
    }

    @MainActor
    private struct Rig {
        let store: ManualSleepStore
        let provider: FakeMotionHistoryProvider
        let combined: CombinedSleepStore

        func run(at now: Date) async throws {
            try await NightDetectionService(provider: provider, manualStore: store, combined: combined)
                .run(now: now, calendar: calendar)
        }

        func night(_ month: Int, _ d: Int) throws -> (entry: SleepEntry?, detectedNoSleep: Bool) {
            let entry = try store.entries().first { $0.end.map(calendar.startOfDay(for:)) == day(month, d) }
            return (entry, try store.detectedNoSleepDays().contains(day(month, d)))
        }
    }

    private func rig(_ history: [MotionRecord], others: [any SleepStore] = []) -> Rig {
        let store = makeStore()
        return Rig(store: store, provider: FakeMotionHistoryProvider(history: history),
                   combined: CombinedSleepStore([store] + others))
    }

    @Test func backFillResolvesEveryNightOfTheWeekInOnePass() async throws {
        // Night ending 6 May moves throughout (records continue every evening, so coverage is full).
        var history = week(skippingNight: 5)
        history.append(MotionRecord(start: date(5, 5, 23, 30), isStill: false))
        history.sort { $0.start < $1.start }
        let r = rig(history)
        try await r.run(at: date(5, 9, 15))
        for d in 3...9 where d != 6 {
            let night = try r.night(5, d)
            #expect(night.entry?.origin == .motionDetected, "night ending 5 May \(d)")
            #expect(night.entry?.interval == DateInterval(start: date(5, d - 1, 23), end: date(5, d, 8)))
            #expect(night.entry?.detectionFinal == true)
        }
        #expect(try r.night(5, 6).detectedNoSleep)
        // Nothing is waiting for the user: every night is an entry or a marker, and re-running changes nothing.
        let count = try r.store.entries().count
        try await r.run(at: date(5, 9, 16))
        #expect(try r.store.entries().count == count)
    }

    @Test func handEditSurvivesReDetection() async throws {
        let r = rig(week())
        try await r.run(at: date(5, 9, 15))
        let detected = try #require(try r.night(5, 8).entry)
        try r.store.update(detected, start: date(5, 7, 22, 30), end: date(5, 8, 6, 45))
        try await r.run(at: date(5, 9, 16))
        let nights = try r.store.entries().filter { $0.end.map(calendar.startOfDay(for:)) == day(5, 8) }
        #expect(nights.count == 1)
        #expect(nights[0].origin == .typed)
        #expect(nights[0].start == date(5, 7, 22, 30))
    }

    @Test func deletingADetectedNightOrMarkerIsNeverUndone() async throws {
        let r = rig(week(skippingNight: 5))
        try await r.run(at: date(5, 9, 15))
        try r.store.delete(try #require(try r.night(5, 8).entry))
        try r.store.unmarkNoSleep(nightEndingOn: day(5, 6))
        try await r.run(at: date(5, 9, 16))
        #expect(try r.night(5, 8).entry == nil)
        #expect(try !r.night(5, 6).detectedNoSleep)
    }

    @Test func deniedOrUnavailableMotionNeverProducesNoSleep() async throws {
        for setup in [{ (p: FakeMotionHistoryProvider) in p.authorization = .denied },
                      { (p: FakeMotionHistoryProvider) in p.isAvailable = false }] {
            let r = rig([])
            setup(r.provider)
            try await r.run(at: date(5, 9, 15))
            #expect(try r.store.entries().isEmpty)
            #expect(try r.store.detectedNoSleepDays().isEmpty)
        }
        // Allowed but with no history at all: missing, not an all-nighter.
        let empty = rig([])
        try await empty.run(at: date(5, 9, 15))
        #expect(try empty.store.detectedNoSleepDays().isEmpty)
    }

    @Test func provisionalNoSleepIsReplacedByALateStretch() async throws {
        // Moving all night into 9 May; the phone lies still 09:10–10:20. With no stored nights yet the habitual wake
        // is the default 07:00, so "no sleep" is provisional from 09:00.
        let history = [MotionRecord(start: date(5, 8, 18), isStill: false),
                       MotionRecord(start: date(5, 9, 9, 10), isStill: true),
                       MotionRecord(start: date(5, 9, 10, 20), isStill: false)]
        let r = rig(history)
        r.provider.history = history.filter { $0.start < date(5, 9, 9, 5) }
        try await r.run(at: date(5, 9, 9, 5))
        #expect(try r.night(5, 9).detectedNoSleep)
        r.provider.history = history
        try await r.run(at: date(5, 9, 10, 40))
        #expect(try !r.night(5, 9).detectedNoSleep)
        #expect(try r.night(5, 9).entry?.interval == DateInterval(start: date(5, 9, 9, 10), end: date(5, 9, 10, 20)))
    }

    @Test func firstPassUsesTheSameWakeHistoryAsALaterRefresh() async throws {
        // Six completed nights ending at 08:00. A default 07:00 wake would
        // wrongly add a provisional zero an hour early on a fresh install.
        let r = rig(week(skippingNight: 8))
        let early = date(5, 9, 9, 5)
        for _ in 0..<2 {
            try await r.run(at: early)
            #expect(try r.store.entries().count == 6)
            #expect(try !r.night(5, 9).detectedNoSleep)
        }
        try await r.run(at: date(5, 9, 10))
        #expect(try r.night(5, 9).detectedNoSleep)
    }

    @Test func higherRankedDataReplacesADetection() async throws {
        let r = rig(week())
        try await r.run(at: date(5, 9, 15))
        let health = StubStore([SleepSample(start: date(5, 7, 23, 30), end: date(5, 8, 6), kind: .asleep, source: "x")])
        let ranked = Rig(store: r.store, provider: r.provider, combined: CombinedSleepStore([r.store, health]))
        try await ranked.run(at: date(5, 9, 16))
        #expect(try r.night(5, 8).entry == nil)
        // A typed entry for the night does the same.
        try r.store.add(start: date(5, 8, 23), end: date(5, 9, 7))
        try await r.run(at: date(5, 9, 17))
        #expect(try r.store.entries().filter { $0.end.map(calendar.startOfDay(for:)) == day(5, 9) }.map(\.origin)
                == [.typed])
    }

    @Test func automationWakeUpReplacesTheNightsDetection() async throws {
        let r = rig(week())
        try await r.run(at: date(5, 9, 15))
        #expect(try r.night(5, 9).entry?.origin == .motionDetected)
        try r.store.logBedtime(at: date(5, 8, 23))
        try r.store.logWakeUp(at: date(5, 9, 7))
        #expect(try r.store.entries().filter { $0.end.map(calendar.startOfDay(for:)) == day(5, 9) }.map(\.origin)
                == [.automation])
    }

    @Test func loggingANapPreservesTheNightAndItsDebtContribution() async throws {
        for skipped in [nil, 8] as [Int?] {
            let r = rig(week(skippingNight: skipped))
            let now = date(5, 9, 15)
            try await r.run(at: now)
            try r.store.logBedtime(at: date(5, 9, 15, 30))
            try r.store.logWakeUp(at: date(5, 9, 16))
            let end = date(5, 9, 17)
            let history = try await r.combined.history(days: 1, endingAt: end, calendar: calendar)
            let today = try #require(history.days.first)
            #expect(today.hasNightData)
            #expect(today.noSleepDetected == (skipped != nil))
            #expect(today.naps.count == 1)
            let ledger = DebtLedger.compute(days: history.days, today: end, sleepNeedHours: 8, calendar: calendar)
            #expect(ledger.entries.last?.sleepHours == (skipped == nil ? 9.5 : 0.5))
        }
    }

    @Test func aBedtimeAloneMovesTheDetectedStartAndNeedsNoWakeUp() async throws {
        // Phone still from 23:00, its owner up until 00:30.
        let r = rig(week())
        try r.store.logBedtime(at: date(5, 9, 0, 30))
        try await r.run(at: date(5, 9, 12))
        let first = try #require(try r.night(5, 9).entry)
        #expect(first.start == date(5, 9, 0, 30) && first.origin == .motionDetected)
        #expect(try r.store.openEntry() == nil)
        // The bedtime still holds when the closed night is decided for good, and after a rule change.
        try await r.run(at: date(5, 9, 15))
        #expect(try r.night(5, 9).entry?.start == date(5, 9, 0, 30))
        try await NightDetectionService(provider: r.provider, manualStore: r.store, combined: r.combined)
            .run(now: date(5, 9, 16), calendar: calendar, redecide: true)
        #expect(try r.night(5, 9).entry?.start == date(5, 9, 0, 30))
    }

    @Test func eveningAppUseMovesTheDetectedStartForGood() async throws {
        // Phone still from 23:00 every night. On the last one its owner had the app open until 23:50, then at 04:00.
        let r = rig(week())
        for use in [date(5, 8, 23, 40), date(5, 8, 23, 50), date(5, 9, 4), date(5, 9, 8, 5)] { try r.store.logAppUse(at: use) }
        try await r.run(at: date(5, 9, 12))
        #expect(try r.night(5, 9).entry?.interval == DateInterval(start: date(5, 8, 23, 50), end: date(5, 9, 8)))
        #expect(try r.night(5, 9).entry?.origin == .motionDetected)
        #expect(try r.night(5, 8).entry?.start == date(5, 7, 23))
        // The same once the night is closed, and when it is decided again after a rule change.
        try await r.run(at: date(5, 9, 15))
        try await NightDetectionService(provider: r.provider, manualStore: r.store, combined: r.combined)
            .run(now: date(5, 9, 16), calendar: calendar, redecide: true)
        #expect(try r.night(5, 9).entry?.start == date(5, 8, 23, 50))
    }

    @Test func appUseNeverOverridesAHandEditAndIsForgotten() async throws {
        let r = rig(week())
        try await r.run(at: date(5, 9, 12))
        let detected = try #require(try r.night(5, 9).entry)
        try r.store.update(detected, start: date(5, 8, 23, 10), end: date(5, 9, 8))
        try r.store.logAppUse(at: date(5, 8, 23, 50))
        try await r.run(at: date(5, 9, 15))
        #expect(try r.night(5, 9).entry?.start == date(5, 8, 23, 10))
        try r.store.logAppUse(at: date(5, 20, 12))
        #expect(try r.store.appUses() == [date(5, 20, 12)])
    }

    @Test func aBackgroundLaunchIsNotAppUse() throws {
        let environment = AppEnvironment.preview()
        environment.noteUse(inFront: true, at: date(5, 8, 20))
        #expect(try environment.manual.appUses().isEmpty)
        environment.recordsUse = true
        environment.noteUse(inFront: false, at: date(5, 8, 21))
        #expect(try environment.manual.appUses().isEmpty)
        for (minute, inFront) in [(0, true), (10, false), (30, false)] {
            environment.noteUse(inFront: inFront, at: date(5, 8, 23, minute))
        }
        #expect(try environment.manual.appUses() == [date(5, 8, 23), date(5, 8, 23, 10)])
    }

    @Test func aBedtimeAfterTheDetectedNightStaysOpen() async throws {
        let r = rig(week())
        let tonight = date(5, 9, 12, 30)
        try r.store.logBedtime(at: tonight)
        try await r.run(at: date(5, 9, 13))
        #expect(try r.store.openEntry()?.start == tonight)
        #expect(try r.night(5, 9).entry?.start == date(5, 8, 23))
    }

    @Test func automationCannotUndoAHandMarkedAllNighter() async throws {
        let r = rig([])
        try r.store.logBedtime(at: date(5, 8, 23))
        try r.store.markNoSleep(nightEndingOn: day(5, 9))
        try r.store.logWakeUp(at: date(5, 9, 7))
        #expect(try r.store.noSleepDays() == [day(5, 9)])
        let history = try await r.combined.history(days: 1, endingAt: date(5, 9, 15), calendar: calendar)
        #expect(history.days.first?.totalSleep == 0)
    }

    @Test func handLoggedMainSleepSupersedesMotionEvenWithoutAccess() async throws {
        let r = rig(week())
        let now = date(5, 9, 15)
        try await r.run(at: now)
        r.provider.authorization = .denied
        try r.store.add(start: date(5, 9, 1), end: date(5, 9, 6))
        try await r.run(at: now)
        let history = try await r.combined.history(days: 1, endingAt: now, calendar: calendar)
        let today = try #require(history.days.first)
        #expect(today.totalSleep == 5 * 3600)
        #expect(history.days.first?.mainSleep.first?.origins == [.typed])
    }

    @Test func editingADetectionIntoANapDoesNotRecreateTheRejectedNight() async throws {
        let r = rig(week())
        let now = date(5, 9, 15)
        try await r.run(at: now)
        let rejected = try #require(try r.night(5, 9).entry)
        try r.store.update(rejected, start: date(5, 9, 13), end: date(5, 9, 14))
        try await r.run(at: now)
        let history = try await r.combined.history(days: 1, endingAt: now, calendar: calendar)
        #expect(history.days.first?.hasNightData == false)
        #expect(history.days.first?.naps.first?.origins == [.typed])
    }
}

@MainActor
struct PersistenceTests {
    @Test func entriesSurviveReopeningTheStore() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "sleep-test-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        func open() throws -> ModelContainer {
            try ModelContainer(for: Persistence.schema, configurations: ModelConfiguration(schema: Persistence.schema, url: url))
        }
        do {
            let store = makeStore(try open())
            try store.add(start: date(5, 1, 23), end: date(5, 2, 7))
            try store.markNoSleep(nightEndingOn: day(5, 4))
        }
        let reopened = makeStore(try open())
        #expect(try reopened.entries().map(\.start) == [date(5, 1, 23)])
        #expect(try reopened.noSleepDays() == [day(5, 4)])
    }
}
