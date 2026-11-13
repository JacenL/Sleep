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

    @Test func implausiblyLongEpisodeNeedsReviewAndIsNotCounted() async throws {
        let store = makeStore()
        try store.logBedtime(at: date(5, 1, 23))
        #expect(try store.logWakeUp(at: date(5, 2, 17)) == .needsReview)
        #expect(try store.entriesNeedingReview().count == 1)
        #expect(try store.currentRecords(in: DateInterval(start: date(5, 1, 0), end: date(5, 3, 0))).samples.isEmpty)
    }

    @Test func staleOpenBedtimeIsClosedForReviewBeforeANewOne() async throws {
        let store = makeStore()
        try store.logBedtime(at: date(5, 1, 23))
        #expect(try store.logBedtime(at: date(5, 2, 23)) == .started)
        #expect(try store.entriesNeedingReview().count == 1)
        #expect(try store.openEntry()?.start == date(5, 2, 23))
    }

    @Test func editingAnEntryMakesItTyped() async throws {
        let store = makeStore()
        try store.logBedtime(at: date(5, 1, 23))
        try store.logWakeUp(at: date(5, 2, 17))
        let entry = try #require(try store.entriesNeedingReview().first)
        try store.update(entry, start: date(5, 1, 23), end: date(5, 2, 7))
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
struct MotionSuggestionTests {
    private let stillNight = [MotionRecord(start: date(5, 1, 18), isStill: false),
                              MotionRecord(start: date(5, 1, 23, 40), isStill: true),
                              MotionRecord(start: date(5, 2, 7, 10), isStill: false)]

    private func refresh(_ store: ManualSleepStore, days: [SleepDay] = [], now: Date = date(5, 2, 12),
                         history: [MotionRecord]? = nil) async throws {
        let provider = FakeMotionHistoryProvider(history: history ?? stillNight)
        try await MotionSuggestionService(provider: provider, manualStore: store)
            .refresh(days: days, now: now, calendar: calendar)
    }

    @Test func suggestsANightWithNoDataAndKeepsItOutOfTheRecords() async throws {
        let store = makeStore()
        try await refresh(store)
        let suggestion = try #require(try store.pendingSuggestions().first)
        #expect(suggestion.interval == DateInterval(start: date(5, 1, 23, 40), end: date(5, 2, 7, 10)))
        #expect(try store.currentRecords(in: DateInterval(start: date(5, 1, 0), end: date(5, 3, 0))).samples.isEmpty)
    }

    @Test func doesNotSuggestForANightThatHasDataOrIsMarked() async throws {
        let store = makeStore()
        try await refresh(store, days: [SleepDay(day: day(5, 2), noSleepMarked: true)])
        #expect(try store.pendingSuggestions().isEmpty)
    }

    @Test func confirmingCreatesAMotionConfirmedEntry() async throws {
        let store = makeStore()
        try await refresh(store)
        try store.confirm(try #require(try store.pendingSuggestions().first))
        let samples = try store.currentRecords(in: DateInterval(start: date(5, 1, 0), end: date(5, 3, 0))).samples
        #expect(samples.map(\.origin) == [.motionConfirmed])
        #expect(try store.pendingSuggestions().isEmpty)
        // Not offered again on the next refresh.
        try await refresh(store)
        #expect(try store.pendingSuggestions().isEmpty)
    }

    @Test func rejectingMarksTheNightAsNotSlept() async throws {
        let store = makeStore()
        try await refresh(store)
        try store.rejectAsNoSleep(try #require(try store.pendingSuggestions().first))
        #expect(try store.noSleepDays() == [day(5, 2)])
    }

    @Test func aNightInProgressIsUpdatedLater() async throws {
        let store = makeStore()
        let ongoing = [MotionRecord(start: date(5, 1, 23), isStill: true)]
        try await refresh(store, now: date(5, 2, 4), history: ongoing)
        #expect(try store.pendingSuggestions().first?.end == date(5, 2, 4))
        try await refresh(store, now: date(5, 2, 12), history: ongoing + [MotionRecord(start: date(5, 2, 7), isStill: false)])
        #expect(try store.pendingSuggestions().count == 1)
        #expect(try store.pendingSuggestions().first?.end == date(5, 2, 7))
    }

    @Test func isWithdrawnWhenTheNightGetsDataElsewhere() async throws {
        let store = makeStore()
        try await refresh(store)
        let night = SleepEpisode(fragments: [DateInterval(start: date(5, 1, 23), end: date(5, 2, 7))], quality: .recorded,
                                 origins: [.healthKit])
        try await refresh(store, days: [SleepDay(day: day(5, 2), mainSleep: [night])])
        #expect(try store.pendingSuggestions().isEmpty)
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
