import Foundation
import SleepScience
import SwiftData
import Testing
@testable import Sleep

private func inZone(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

/// What must survive between detection passes: which night a stored stretch belongs to, what the user corrected, and
/// the bedtime they tapped. Reported in a review on codex/review.
@MainActor
struct DetectionStorageTests {
    private final class Place {
        var calendar: Calendar
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        init(_ calendar: Calendar) { self.calendar = calendar }
        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    private let place: Place
    private let store: ManualSleepStore
    private let provider = FakeMotionHistoryProvider()

    init() throws {
        let place = Place(inZone("UTC"))
        self.place = place
        try FileManager.default.createDirectory(at: place.folder, withIntermediateDirectories: true)
        // A file, since an entry deleted from one can behave differently from an entry in memory.
        let container = try ModelContainer(for: Persistence.schema,
                                           configurations: ModelConfiguration(schema: Persistence.schema, url: place.folder.appending(path: "test.store")))
        store = ManualSleepStore(container: container, calendar: { place.calendar })
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        place.calendar.date(from: DateComponents(year: 2031, month: 2, day: day, hour: hour, minute: minute))!
    }

    /// Still from 21:00 on the 18th to 05:00 on the 19th.
    private var night: [MotionRecord] {
        [MotionRecord(start: date(18, 17), isStill: false), MotionRecord(start: date(18, 21), isStill: true),
         MotionRecord(start: date(19, 5), isStill: false)]
    }

    /// Up at 00:30, then up with the phone from 01:30 to 02:00, then in bed until 08:00.
    private var broken: [MotionRecord] {
        [MotionRecord(start: date(18, 17), isStill: false), MotionRecord(start: date(18, 21), isStill: true),
         MotionRecord(start: date(19, 0, 30), isStill: false), MotionRecord(start: date(19, 0, 40), isStill: true),
         MotionRecord(start: date(19, 1, 30), isStill: false), MotionRecord(start: date(19, 2), isStill: true),
         MotionRecord(start: date(19, 8), isStill: false)]
    }

    /// The first stretch is stored at 01:50 and dropped at 07:00, when a longer one is under way.
    private func removedEntry() async throws -> SleepEntry {
        try await detect(broken, at: date(19, 1, 50))
        let entry = try #require(try detected().first)
        try await detect(broken, at: date(19, 7))
        #expect(try detected().isEmpty)
        return entry
    }

    @discardableResult
    private func detect(_ history: [MotionRecord], at now: Date, redecide: Bool = false) async throws -> NightDetectionService.Outcome {
        provider.history = history.filter { $0.start <= now }
        return try await NightDetectionService(provider: provider, manualStore: store, combined: CombinedSleepStore([store]))
            .run(now: now, calendar: place.calendar, redecide: redecide)
    }

    private func detected() throws -> [SleepEntry] { try store.entries().filter { $0.origin == .motionDetected } }

    /// Ten hours east, an ordinary night ends in the evening, where only the start of the next night used to end.
    @Test func travelKeepsTwoNightsApart() throws {
        let first = DateInterval(start: date(18, 2), end: date(18, 9))
        let second = DateInterval(start: date(18, 21), end: date(19, 4))
        try store.store(.night(first), nightEndingOn: date(18, 0), final: true, now: date(18, 15))
        try store.store(.night(second), nightEndingOn: date(19, 0), final: true, now: date(19, 15))
        place.calendar = inZone("Australia/Brisbane")
        // 19:00 on the 18th and 14:00 on the 19th, local time.
        #expect(try store.hasFinalDetection(nightEndingOn: date(18, 0)))
        try store.add(start: date(19, 6), end: date(19, 13))
        #expect(try detected().map(\.interval) == [first])
    }

    @Test func aStretchEndingBeforeMidnightStillBelongsToTheNextDay() throws {
        let early = DateInterval(start: date(18, 21, 30), end: date(18, 23, 30))
        try store.store(.night(early), nightEndingOn: date(19, 0), final: true, now: date(19, 15))
        #expect(try store.hasFinalDetection(nightEndingOn: date(19, 0)))
        #expect(try !store.hasFinalDetection(nightEndingOn: date(18, 0)))
    }

    /// A pass can remove the entry while its editor is open. Saving is still a correction of that night.
    @Test func anEditOfARemovedNightStillRejectsIt() async throws {
        let edited = try await removedEntry()
        try store.update(edited, start: date(19, 12), end: date(19, 12, 30), now: date(19, 13))
        try await detect(broken, at: date(19, 14, 30))
        #expect(try store.entries().map(\.interval) == [DateInterval(start: date(19, 12), end: date(19, 12, 30))])
    }

    @Test func deletingARemovedNightStillRejectsIt() async throws {
        try store.delete(try await removedEntry())
        try await detect(broken, at: date(19, 14, 30))
        #expect(try store.entries().isEmpty)
    }

    @Test func aFailedReadKeepsTheLoggedBedtime() async throws {
        try store.logBedtime(at: date(18, 22, 45))
        try await detect(night, at: date(19, 6))
        #expect(try detected().first?.start == date(18, 22, 45))
        try await detect([], at: date(19, 6, 5))
        try await detect(night, at: date(19, 14, 30))
        #expect(try detected().map(\.interval) == [DateInterval(start: date(18, 22, 45), end: date(19, 5))])
        #expect(try store.openEntry() == nil)
    }

    @Test func goingBackToBedKeepsTheLoggedBedtime() async throws {
        try store.logBedtime(at: date(18, 22, 45))
        _ = try await removedEntry()
        #expect(try store.openEntry()?.start == date(18, 22, 45))
        // The later, longer stretch is the night, so the bedtime is used up without moving its start.
        try await detect(broken, at: date(19, 14, 30))
        #expect(try detected().map(\.interval) == [DateInterval(start: date(19, 2), end: date(19, 8))])
        #expect(try store.openEntry() == nil)
    }

    // MARK: A wake-up tap after motion has used the bedtime

    @Test func aWakeUpTapWinsUntilTheNightCloses() async throws {
        try store.logBedtime(at: date(18, 22, 45))
        try await detect(night, at: date(19, 6))
        #expect(try store.openEntry() == nil)
        #expect(try store.bedtimeAwaitingWake(at: date(19, 6)) == date(18, 22, 45))
        #expect(try store.logWakeUp(at: date(19, 6, 10)) == .logged)
        for hour in [7, 15] { try await detect(night, at: date(19, hour)) }
        #expect(try store.entries().map(\.origin) == [.automation])
        #expect(try store.entries().map(\.interval) == [DateInterval(start: date(18, 22, 45), end: date(19, 6, 10))])
        #expect(try store.logWakeUp(at: date(19, 6, 20)) == .ignoredNoOpenBedtime)
    }

    @Test func aWakeUpTapAfterTheNightClosesChangesNothing() async throws {
        try store.logBedtime(at: date(18, 22, 45))
        try await detect(night, at: date(19, 6))
        #expect(try store.bedtimeAwaitingWake(at: date(19, 13, 59)) != nil)
        #expect(try store.bedtimeAwaitingWake(at: date(19, 14)) == nil)
        #expect(try store.logWakeUp(at: date(19, 14)) == .ignoredNoOpenBedtime)
        #expect(try detected().count == 1)
    }

    /// Under 3 hours, so both stay, and the same bedtime can't be ended a second time.
    @Test func aShortNightIsExtendedOnce() async throws {
        try store.logBedtime(at: date(19, 2, 30))
        try await detect(night, at: date(19, 5, 20))
        #expect(try store.logWakeUp(at: date(19, 5, 20)) == .logged)
        #expect(try detected().map(\.interval) == [DateInterval(start: date(19, 2, 30), end: date(19, 5))])
        #expect(try store.logWakeUp(at: date(19, 12)) == .ignoredNoOpenBedtime)
        let days = try await CombinedSleepStore([store]).history(days: 1, endingAt: date(19, 15), calendar: place.calendar).days
        #expect(try #require(days.first).totalSleep == 170 * 60)
    }

    @Test func aWakeUpTapNeedsABedtimeAndRespectsCorrections() async throws {
        try await detect(night, at: date(19, 6))
        #expect(try store.logWakeUp(at: date(19, 6, 10)) == .ignoredNoOpenBedtime)
        try store.logBedtime(at: date(19, 6, 15))
        try store.delete(try #require(try store.openEntry()))
        let found = try #require(try detected().first)
        found.loggedBedtime = date(18, 22, 45)
        try store.update(found, start: date(18, 22), end: date(19, 4))
        #expect(try store.logWakeUp(at: date(19, 6, 20)) == .ignoredNoOpenBedtime)
        #expect(try store.entries().map(\.interval) == [DateInterval(start: date(18, 22), end: date(19, 4))])
    }

    /// Opening Settings runs detection, which uses the bedtime. The button must still offer "I'm awake".
    @Test func settingsStillOffersTheWakeUpTap() async throws {
        let cal = Calendar.current
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2031, month: 2, day: day, hour: hour, minute: minute))!
        }
        let motion = FakeMotionHistoryProvider(history: [MotionRecord(start: at(18, 17), isStill: false),
                                                         MotionRecord(start: at(18, 21), isStill: true),
                                                         MotionRecord(start: at(19, 5), isStill: false)])
        let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion)
        try env.manual.logBedtime(at: at(18, 22, 45))
        let model = SleepDataViewModel(env: env)
        await model.load(now: at(19, 6))
        #expect(try env.manual.openEntry() == nil)
        #expect(model.openBedtime == at(18, 22, 45))
        await model.load(now: at(19, 14, 30))
        #expect(model.openBedtime == nil)
    }

    @Test func aNewRuleIsTriedAgainAfterAnEmptyRead() async throws {
        try await detect(night, at: date(19, 15))
        #expect(try await detect([], at: date(19, 16), redecide: true) == .init(completed: true, appliedRule: false))
        #expect(try detected().count == 1)
        #expect(try await detect(night, at: date(19, 17), redecide: true) == .init(completed: true, appliedRule: true))
    }
}
