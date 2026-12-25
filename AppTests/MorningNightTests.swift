import Foundation
import SleepScience
import Testing
@testable import Sleep

/// Last night appears as soon as the app is opened in the morning, and settles by itself (SCIENCE.md 3.1). Invented times.
@MainActor struct MorningNightTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()
    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 5, day: d, hour: h, minute: m))!
    }
    private func service(_ history: [MotionRecord]) -> (NightDetectionService, ManualSleepStore, FakeMotionHistoryProvider) {
        let cal = cal
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        let motion = FakeMotionHistoryProvider(history: history)
        return (NightDetectionService(provider: motion, manualStore: store, combined: CombinedSleepStore([store])), store, motion)
    }
    private var morning: [MotionRecord] {
        [MotionRecord(start: at(8, 8), isStill: false), MotionRecord(start: at(8, 22, 15), isStill: true),
         MotionRecord(start: at(9, 6, 20), isStill: false)]
    }

    @Test func openingShowsTheNightAndMovementSettlesIt() async throws {
        let (service, store, _) = service(morning)
        try await service.run(now: at(9, 6, 22), calendar: cal)
        #expect(try store.entries().isEmpty)

        try await service.run(now: at(9, 6, 22), calendar: cal, openSince: at(9, 6, 22))
        let entry = try #require(try store.entries().first)
        #expect(entry.start == at(8, 22, 15))
        #expect(abs(try #require(entry.end).timeIntervalSince(at(9, 6, 20))) <= 150)
        #expect(entry.origin == .motionDetected)
        #expect(store.nightSoFar == cal.startOfDay(for: at(9, 7)))
        #expect(try !store.hasFinalDetection(nightEndingOn: at(9, 0)))

        // Still open twenty minutes later: the same night, now confirmed, in the same row.
        try await service.run(now: at(9, 6, 42), calendar: cal, openSince: at(9, 6, 22))
        #expect(try store.entries().map(\.interval) == [DateInterval(start: at(8, 22, 15), end: at(9, 6, 20))])
        #expect(store.nightSoFar == nil)
    }

    @Test func goingBackToSleepReplacesTheNightSoFar() async throws {
        let (service, store, motion) = service(Array(morning.dropLast()) + [MotionRecord(start: at(9, 5), isStill: false)])
        try await service.run(now: at(9, 5, 2), calendar: cal, openSince: at(9, 5, 2))
        #expect(try store.entries().count == 1)
        motion.history += [MotionRecord(start: at(9, 5, 8), isStill: true), MotionRecord(start: at(9, 6, 35), isStill: false)]
        try await service.run(now: at(9, 6, 38), calendar: cal, openSince: at(9, 6, 38))
        let end = try #require(try store.entries().first?.end)
        #expect(try store.entries().count == 1 && abs(end.timeIntervalSince(at(9, 6, 35))) <= 150)
        #expect(store.nightSoFar != nil)
    }

    /// "Good night" sets the earliest start. The night so far uses it, and the longer night after it must too.
    @Test func aLoggedBedtimeOutlivesTheNightSoFar() async throws {
        let (service, store, motion) = service(Array(morning.dropLast()) + [MotionRecord(start: at(9, 5), isStill: false)])
        try store.logBedtime(at: at(8, 22, 45))
        try await service.run(now: at(9, 5, 2), calendar: cal, openSince: at(9, 5, 2))
        #expect(try store.entries().first?.start == at(8, 22, 45))
        #expect(try store.bedtimeAwaitingWake(at: at(9, 5, 3)) == at(8, 22, 45))
        // Closed again, so nothing says the owner is up: the bedtime goes back to waiting.
        try await service.run(now: at(9, 5, 4), calendar: cal)
        #expect(try store.openEntry()?.start == at(8, 22, 45))
        motion.history += [MotionRecord(start: at(9, 5, 8), isStill: true), MotionRecord(start: at(9, 6, 35), isStill: false)]
        try await service.run(now: at(9, 6, 55), calendar: cal)
        #expect(try store.entries().map(\.start) == [at(8, 22, 45)])
        #expect(try store.openEntry() == nil && store.nightSoFar == nil)
    }

    @Test func openingAtBedtimeStoresNothing() async throws {
        let (service, store, _) = service([MotionRecord(start: at(8, 8), isStill: false), MotionRecord(start: at(8, 20, 10), isStill: true),
                                           MotionRecord(start: at(9, 1, 35), isStill: false)])
        try await service.run(now: at(9, 1, 40), calendar: cal, openSince: at(9, 1, 40))
        #expect(try store.entries().isEmpty)
        #expect(store.nightSoFar == nil)
    }

    /// Through the app's own open and close, the way it happens on the phone.
    @Test func onlyAnAppInFrontCountsAsBeingUp() async throws {
        let environment = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(history: morning))
        environment.recordsUse = true
        environment.noteUse(inFront: true, at: at(9, 6, 21))
        environment.noteUse(inFront: false, at: at(9, 6, 22))
        try await environment.runDetection(now: at(9, 6, 23), calendar: cal)
        #expect(try environment.manual.entries().isEmpty)
        environment.noteUse(inFront: true, at: at(9, 6, 24))
        try await environment.runDetection(now: at(9, 6, 24), calendar: cal)
        #expect(try environment.manual.entries().count == 1)
        #expect(environment.manual.nightSoFar == cal.startOfDay(for: at(9, 7)))
    }

    @Test func aHandEntryIsNeverCalledSoFar() async throws {
        let (service, store, _) = service(morning)
        try await service.run(now: at(9, 6, 22), calendar: cal, openSince: at(9, 6, 22))
        try store.add(start: at(8, 22, 30), end: at(9, 6, 10))
        try await service.run(now: at(9, 6, 24), calendar: cal, openSince: at(9, 6, 22))
        #expect(try store.entries().map(\.origin) == [.typed])
        #expect(store.nightSoFar == nil)
    }
}
