import Foundation
import SleepScience
import SwiftData
import Testing
@testable import Sleep

/// A database file that goes away with the test.
@MainActor
final class DiskStore {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    func open(_ schema: Schema = Persistence.schema) throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "Sleep.store")))
    }

    /// What a fresh launch would find.
    func count<T: PersistentModel>(_ type: T.Type) throws -> Int {
        // Held, because a context doesn't keep its container alive.
        let container = try open()
        return try withExtendedLifetime(container) { try ModelContext(container).fetchCount(FetchDescriptor<T>()) }
    }
}

/// A sleep source that holds a read until the test lets it go, so a change can land in the middle of a save.
@MainActor
final class HeldStore: SleepStore {
    var held = false
    var failure: (any Error)?
    var samples: [SleepSample] = []
    private(set) var reads = 0
    private var release: CheckedContinuation<Void, Never>?
    private var arrival: CheckedContinuation<Void, Never>?

    func records(in interval: DateInterval) async throws -> SleepRecords {
        reads += 1
        if held {
            await withCheckedContinuation { continuation in
                release = continuation
                arrival?.resume()
                arrival = nil
            }
        }
        if let failure { throw failure }
        return SleepRecords(samples: samples.filter { $0.interval.intersects(interval) })
    }

    /// Returns once a read is waiting.
    func arrived() async {
        guard release == nil else { return }
        await withCheckedContinuation { arrival = $0 }
    }

    func letGo() {
        held = false
        release?.resume()
        release = nil
    }
}

/// The journal must never cost anyone a record, and never bring one back.
@MainActor
struct JournalSafetyTests {
    private let disk: DiskStore
    private let calendar = Calendar.current
    private var wake: Date { calendar.date(from: DateComponents(year: 2036, month: 3, day: 12, hour: 15))! }

    init() throws { disk = try DiskStore() }

    private func environment(_ source: HeldStore) throws -> AppEnvironment {
        AppEnvironment(container: try disk.open(), healthKit: nil, motion: FakeMotionHistoryProvider(), extraStores: [source])
    }

    private func draft(_ minutes: Int = 25) -> NapDraft {
        var draft = NapDraft(now: wake)
        draft.minutes = minutes
        draft.timing = .now
        return draft
    }

    // MARK: Upgrading

    private static let beforeJournal = Schema([SleepEntry.self, NoSleepMark.self, DetectionSuppression.self, AppSettings.self,
                                               TrackingCheck.self, WakePreference.self, AlertnessCheck.self, AppUse.self])

    /// The version that had the journal and no planned rest.
    private static let beforeRests = Schema([SleepEntry.self, NoSleepMark.self, DetectionSuppression.self, AppSettings.self, TrackingCheck.self,
                                             WakePreference.self, AlertnessCheck.self, AppUse.self, JournalRecord.self])

    /// Every stored value of the eight older kinds of row, in a fixed order.
    private func contents(_ context: ModelContext) throws -> [String] {
        func all<T: PersistentModel>(_ type: T.Type, _ line: (T) -> [Any?]) throws -> [String] {
            try context.fetch(FetchDescriptor<T>()).map { row in
                "\(type) " + line(row).map { $0.map { "\($0)" } ?? "nil" }.joined(separator: "|")
            }.sorted()
        }
        func at(_ date: Date?) -> Any? { date?.timeIntervalSinceReferenceDate }
        return try all(SleepEntry.self) { [$0.id, at($0.start), at($0.end), $0.originRaw, $0.statusRaw, at($0.updatedAt), $0.detectionFinal, at($0.loggedBedtime)] }
            + all(NoSleepMark.self) { [$0.year, $0.month, $0.day, $0.isDetected, $0.detectionFinal] }
            + all(DetectionSuppression.self) { [$0.year, $0.month, $0.day] }
            + all(AppSettings.self) { [$0.sleepNeedHours, $0.fallAsleepMinutes, at($0.lastDetectionRun), $0.circadianTypeRaw, $0.detectionRule] }
            + all(TrackingCheck.self) { [$0.nightID, at($0.day), $0.zone, at($0.diaryStart), at($0.diaryEnd), at($0.phoneStart), at($0.phoneEnd), $0.detectedZero, at($0.under60Start), at($0.under60End), $0.under60Zero] }
            + all(WakePreference.self) { [$0.weekday, $0.minutes] }
            + all(AlertnessCheck.self) { [at($0.recordedAt), $0.zone, $0.modelVersion, $0.rating, $0.targetHours, $0.allowanceMinutes, at($0.wakingDay), $0.rawAlertness, $0.clockOnly, $0.restedFraction, $0.limitedHistory] }
            + all(AppUse.self) { [at($0.at)] }
    }

    @Test(arguments: [false, true]) func upgradingKeepsEveryOlderRecord(fromJournal: Bool) throws {
        var before: [String] = []
        do {
            let container = try disk.open(fromJournal ? Self.beforeRests : Self.beforeJournal)
            let context = container.mainContext
            let night = wake.addingTimeInterval(-16 * 3600)
            context.insert(SleepEntry(start: night, end: night.addingTimeInterval(7 * 3600), origin: .typed, status: .complete, now: wake))
            context.insert(SleepEntry(start: wake.addingTimeInterval(3600), end: nil, origin: .automation, status: .open, now: wake))
            let detected = SleepEntry(start: night.addingTimeInterval(-86400), end: night.addingTimeInterval(-60000), origin: .motionDetected,
                                      status: .complete, now: wake, detectionFinal: true)
            detected.loggedBedtime = night.addingTimeInterval(-86700)
            context.insert(detected)
            context.insert(NoSleepMark(day: wake.addingTimeInterval(-5 * 86400), calendar: calendar))
            context.insert(NoSleepMark(day: wake.addingTimeInterval(-6 * 86400), calendar: calendar, isDetected: true, detectionFinal: true))
            context.insert(DetectionSuppression(day: wake.addingTimeInterval(-7 * 86400), calendar: calendar))
            let settings = AppSettings(sleepNeedHours: 7.75)
            settings.fallAsleepMinutes = 12
            settings.detectionRule = 3
            settings.circadianTypeRaw = "evening"
            settings.lastDetectionRun = wake
            context.insert(settings)
            let rating = AlertnessCheck(date: wake, calendar: calendar, rating: 6, reading: nil, plan: nil)
            rating.rawAlertness = 9.5
            rating.wakingDay = calendar.startOfDay(for: wake)
            context.insert(rating)
            context.insert(AppUse(at: wake))
            let span = DateInterval(start: night, duration: 6 * 3600)
            context.insert(TrackingCheck(day: wake, calendar: calendar, diary: span, standard: .night(span), longerGap: .noSleep(provisional: false)))
            context.insert(WakePreference(weekday: 3, time: ClockTime(hour: 6, minute: 40)))
            try context.save()
            before = try withExtendedLifetime(container) { try contents(context) }
            if fromJournal {
                context.insert(JournalRecord(nap: NightKey(wake, calendar: calendar), minutes: 42))
                try context.save()
            }
        }
        #expect(before.count == 11)
        let older = fromJournal ? 1 : 0
        for reopening in 1...2 {
            let environment = AppEnvironment(container: try disk.open(), healthKit: nil, motion: FakeMotionHistoryProvider())
            let context = environment.container.mainContext
            #expect(try contents(context) == before)
            let notes = try context.fetch(FetchDescriptor<JournalRecord>())
            #expect(notes.count == older + reopening - 1 && notes.compactMap(\.minutes) == (fromJournal ? [42] : []))
            #expect((environment.rests.current != nil) == (reopening == 2))
            try environment.logEvent(.meal, at: wake, now: wake)
            if reopening == 1 {
                context.insert(RestSession(Rest(id: UUID(), start: wake, plannedEnd: wake.addingTimeInterval(1200), alert: .none)))
                try context.save()
            }
        }
        #expect(try disk.count(JournalRecord.self) == older + 2 && disk.count(RestSession.self) == 1)
    }

    // MARK: Changes that land in the middle of a save

    @Test func erasingWhileANapIsCheckedLeavesNothingBehind() async throws {
        let source = HeldStore()
        let environment = try environment(source)
        source.held = true
        let save = Task { try await environment.saveNap(draft(), now: wake) }
        await source.arrived()
        try await environment.eraseAll(now: wake)
        source.letGo()
        await #expect(throws: JournalError.changed) { try await save.value }
        #expect(try environment.manual.entries().isEmpty)
        #expect(try disk.count(SleepEntry.self) == 0)
    }

    @Test func aFailedReadIsNotAClearAfternoon() async throws {
        let source = HeldStore()
        source.failure = Unreadable()
        let environment = try environment(source)
        await #expect(throws: JournalError.unreadable) { try await environment.saveNap(draft(), now: wake) }
        #expect(try environment.manual.entries().isEmpty)
        // The length alone needs no check, and the timed save works once the source does.
        var note = draft()
        note.timing = .unknown
        #expect(try await environment.saveNap(note, now: wake) == .note(NightKey(wake, calendar: calendar)))
        source.failure = nil
        try await environment.saveNap(draft(), now: wake)
        #expect(try environment.manual.entries().count == 1)
    }

    @Test func anEntryAddedDuringTheCheckWins() async throws {
        let source = HeldStore()
        let environment = try environment(source)
        source.held = true
        let save = Task { try await environment.saveNap(draft(), now: wake) }
        await source.arrived()
        let other = try environment.manual.add(start: wake.addingTimeInterval(-3000), end: wake.addingTimeInterval(-1800), now: wake)
        source.letGo()
        let span = try #require(other.interval)
        await #expect(throws: JournalError.nearby(span, .typed)) { try await save.value }
        #expect(try environment.manual.entries().map(\.id) == [other.id])
    }

    @Test func leavingTheFormStopsTheSave() async throws {
        let source = HeldStore()
        let environment = try environment(source)
        source.held = true
        let save = Task { try await environment.saveNap(draft(), now: wake) }
        await source.arrived()
        save.cancel()
        source.letGo()
        await #expect(throws: CancellationError.self) { try await save.value }
        #expect(try environment.manual.entries().isEmpty)
    }

    @Test func aFailedSaveKeepsTheNoteAndAddsNothing() async throws {
        let environment = try environment(HeldStore())
        let night = wake.addingTimeInterval(-15 * 3600)
        try environment.manual.add(start: night, end: night.addingTimeInterval(7 * 3600), now: wake)
        try environment.manual.markNoSleep(nightEndingOn: wake.addingTimeInterval(-3 * 86400))
        var note = draft(31)
        note.timing = .unknown
        try await environment.saveNap(note, now: wake)
        let id = note.newID
        var placed = NapDraft(editing: id, minutes: 31, day: note.day, now: wake)
        placed.timing = .now
        let changes = environment.manual.handChanges
        environment.saveContext = { _ in throw Unreadable() }
        await #expect(throws: Unreadable.self) { try await environment.saveNap(placed, now: wake) }
        #expect(throws: Unreadable.self) { try environment.logEvent(.meal, at: wake, now: wake) }
        await #expect(throws: Unreadable.self) { try await environment.eraseAll(now: wake) }
        #expect(environment.manual.handChanges == changes)
        let context = environment.container.mainContext
        #expect(try context.fetch(FetchDescriptor<JournalRecord>()).map(\.id) == [id])
        #expect(try context.fetchCount(FetchDescriptor<SleepEntry>()) == 1 && disk.count(SleepEntry.self) == 1)
        #expect(try context.fetchCount(FetchDescriptor<NoSleepMark>()) == 1 && disk.count(NoSleepMark.self) == 1)
        #expect(try disk.count(JournalRecord.self) == 1)
        // And the same edit goes through once saving works again.
        environment.saveContext = { try $0.save() }
        try await environment.saveNap(placed, now: wake)
        #expect(try disk.count(JournalRecord.self) == 0)
        #expect(try disk.count(SleepEntry.self) == 2)
    }

    @Test func oneFormSavesOnceAndAnOldFormSavesNothing() async throws {
        let environment = try environment(HeldStore())
        var form = draft(20)
        form.timing = .unknown
        try await environment.saveNap(form, now: wake)
        try await environment.saveNap(form, now: wake)
        let context = environment.container.mainContext
        #expect(try context.fetchCount(FetchDescriptor<JournalRecord>()) == 1)

        var first = NapDraft(editing: form.newID, minutes: 22, day: form.day, now: wake)
        let second = NapDraft(editing: form.newID, minutes: 45, day: form.day, now: wake)
        try await environment.saveNap(first, now: wake)
        await #expect(throws: JournalError.missing) { try await environment.saveNap(second, now: wake) }
        first.timing = .now
        await #expect(throws: JournalError.missing) { try await environment.saveNap(first, now: wake) }
        #expect(try context.fetch(FetchDescriptor<JournalRecord>()).map(\.minutes) == [22])
        #expect(try environment.manual.entries().isEmpty)
        // An activity's id can't be used to turn it into sleep.
        let meal = try environment.logEvent(.meal, at: wake, now: wake)
        var wrong = NapDraft(editing: meal, minutes: 20, day: form.day, now: wake)
        wrong.timing = .now
        await #expect(throws: JournalError.missing) { try await environment.saveNap(wrong, now: wake) }
    }

    // MARK: What counts as clear

    @Test(arguments: [SleepSample.Origin.typed, .automation, .motionDetected, .healthKit])
    func sleepWithinHalfAnHourBlocksANap(_ origin: SleepSample.Origin) async throws {
        let source = HeldStore()
        let environment = try environment(source)
        let nap = DateInterval(start: wake.addingTimeInterval(-25 * 60), end: wake)
        func sample(_ start: Date, _ minutes: Double) -> SleepSample {
            SleepSample(start: start, end: start.addingTimeInterval(minutes * 60), kind: origin.isTimeInBed ? .inBed : .asleep,
                        source: "test", origin: origin)
        }
        let before = nap.start.addingTimeInterval(-20 * 60), after = nap.end
        for (blocking, gap) in [(true, 0.0), (true, 1799), (false, 1800)] {
            for neighbour in [sample(before.addingTimeInterval(-gap), 20), sample(after.addingTimeInterval(gap), 20)] {
                source.samples = [neighbour]
                if blocking {
                    await #expect(throws: JournalError.nearby(neighbour.interval, origin)) { try await environment.saveNap(draft(), now: wake) }
                } else {
                    try await environment.saveNap(draft(), now: wake)
                    try environment.manual.delete(try #require(try environment.manual.entries().first))
                }
            }
        }
        source.samples = [sample(nap.start.addingTimeInterval(300), 5)]
        await #expect(throws: JournalError.self) { try await environment.saveNap(draft(), now: wake) }
    }

    @Test func beingAwakeInHealthOnlyMattersDuringTheNap() async throws {
        let source = HeldStore()
        let environment = try environment(source)
        let start = wake.addingTimeInterval(-25 * 60)
        let awake = SleepSample(start: start.addingTimeInterval(-600), end: start.addingTimeInterval(60), kind: .awake, source: "test", origin: .healthKit)
        source.samples = [awake]
        await #expect(throws: JournalError.awake(awake.interval)) { try await environment.saveNap(draft(), now: wake) }
        source.samples = [SleepSample(start: start.addingTimeInterval(-600), end: start, kind: .awake, source: "test", origin: .healthKit)]
        try await environment.saveNap(draft(), now: wake)
    }

    @Test func anOpenBedtimeIsLeftAlone() async throws {
        let environment = try environment(HeldStore())
        let bedtime = wake.addingTimeInterval(-3600)
        try environment.manual.logBedtime(at: bedtime)
        await #expect(throws: JournalError.openBedtime(bedtime)) { try await environment.saveNap(draft(), now: wake) }
        #expect(try environment.manual.openEntry()?.start == bedtime)
        // A nap well before that bedtime is a separate matter.
        var earlier = draft()
        earlier.timing = .earlier
        earlier.wake = bedtime.addingTimeInterval(-1800)
        try await environment.saveNap(earlier, now: wake)
        #expect(try environment.manual.openEntry()?.start == bedtime)
        #expect(try environment.manual.entries().count == 2)
    }

    // MARK: Dates

    @Test func anOldNoteKeepsItsDateUntilATimeIsPicked() throws {
        let day = NightKey(year: 2036, month: 3, day: 2)
        var old = NapDraft(editing: UUID(), minutes: 20, day: day, now: wake)
        #expect(old.timings() == [.unknown, .earlier])
        #expect(NapDraft(now: wake).timings() == NapDraft.Timing.allCases)
        old.timing = .earlier
        #expect(old.problem(now: wake) == .chooseTime && old.interval == nil)
        #expect(old.day == day)
    }

    /// Clocks go forward at midnight there, so the day starts at 01:00.
    @Test func aDayWithoutAMidnightStillHoldsANote() async throws {
        var chile = Calendar(identifier: .gregorian)
        chile.timeZone = TimeZone(identifier: "America/Santiago")!
        let noon = chile.date(from: DateComponents(year: 2024, month: 9, day: 8, hour: 12))!
        let environment = try environment(HeldStore())
        var note = NapDraft(day: noon, now: noon, calendar: chile)
        note.minutes = 15
        try await environment.saveNap(note, now: noon, calendar: chile)
        let place = chile
        let model = DayLogModel(environment: environment, day: noon, now: noon, calendar: { place })
        await model.load(now: noon)
        #expect(model.notes.map(\.minutes) == [15])
    }

    @Test func notesKeepTheirDateAfterTravelAndActivitiesKeepTheirInstant() async throws {
        final class Place { var zone = "Pacific/Auckland" }
        let place = Place()
        func here() -> Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: place.zone)!
            return calendar
        }
        let environment = try environment(HeldStore())
        let morning = here().date(from: DateComponents(year: 2036, month: 3, day: 9, hour: 9))!
        let now = morning.addingTimeInterval(86400)
        var note = NapDraft(day: morning, now: now, calendar: here())
        note.minutes = 15
        try await environment.saveNap(note, now: now, calendar: here())
        try environment.logEvent(.caffeine, at: morning, now: now, calendar: here())
        let model = DayLogModel(environment: environment, day: morning, now: now, calendar: here)
        await model.load(now: now)
        #expect(model.notes.count == 1 && model.rows.count == 1)
        // The same screen after landing in Los Angeles: still the 9th, where that coffee was on the 8th.
        place.zone = "America/Los_Angeles"
        await model.load(now: now)
        #expect(model.key == NightKey(year: 2036, month: 3, day: 9))
        #expect(model.notes.count == 1 && model.rows.isEmpty)
        model.move(-1, now: now)
        await model.load(now: now)
        #expect(model.notes.isEmpty && model.rows.map(\.time) == [morning])
    }

    // MARK: Reading a day

    @Test func anOldNapIsStillInItsDay() async throws {
        let environment = try environment(HeldStore())
        let end = calendar.date(byAdding: .day, value: -(Dashboard.historyDays + 40), to: wake)!
        var nap = NapDraft(day: end, now: wake)
        nap.minutes = 40
        nap.timing = .earlier
        nap.wake = end
        try await environment.saveNap(nap, now: wake)
        let model = DayLogModel(environment: environment, day: end, now: wake)
        #expect(!model.hasLoaded)
        await model.load(now: wake)
        #expect(model.hasLoaded && model.rows.map(\.kind) == [.nap] && model.rows.map(\.time) == [end])
        model.show(wake, now: wake)
        #expect(!model.hasLoaded && model.rows.isEmpty)
    }

    @Test func aReadForADateLeftBehindIsDropped() async throws {
        let source = HeldStore()
        let environment = try environment(source)
        try environment.manual.add(start: wake.addingTimeInterval(-1500), end: wake, now: wake)
        let model = DayLogModel(environment: environment, day: wake, now: wake)
        source.held = true
        let slow = Task { await model.load(now: wake) }
        await source.arrived()
        model.move(-1, now: wake)
        source.letGo()
        await slow.value
        #expect(model.rows.isEmpty && !model.hasLoaded)
        source.failure = Unreadable()
        await model.load(now: wake)
        #expect(model.hasLoaded && model.incomplete)
    }

    @Test func rowsThatCannotBeReadAreNotCalledNaps() async throws {
        let environment = try environment(HeldStore())
        let context = environment.container.mainContext
        let unknown = JournalRecord(event: .meal, at: wake, calendar: calendar)
        unknown.eventRaw = "brunch"
        let mixed = JournalRecord(nap: NightKey(wake, calendar: calendar), minutes: 20)
        mixed.time = wake
        let tooLong = JournalRecord(nap: NightKey(wake, calendar: calendar), minutes: 400)
        for row in [unknown, mixed, tooLong] { context.insert(row) }
        try context.save()
        let model = DayLogModel(environment: environment, day: wake, now: wake)
        await model.load(now: wake)
        #expect(model.rows.isEmpty && model.notes.count == 3)
        #expect(model.notes.allSatisfy { $0.minutes == nil })
        let file = try #require(try environment.exportFiles().last)
        #expect(file.table.dropFirst().allSatisfy { $0[1] == "unreadable" && $0[2].isEmpty && $0[3].isEmpty })
        try environment.deleteNote(try #require(model.notes.first?.id))
        #expect(try context.fetchCount(FetchDescriptor<JournalRecord>()) == 2)
    }

    @Test func todayFollowsMidnightButAnEarlierDayStays() throws {
        let environment = try environment(HeldStore())
        let tomorrow = wake.addingTimeInterval(86400)
        let today = DayLogModel(environment: environment, day: wake, now: wake)
        today.dayChanged(now: tomorrow)
        #expect(today.isToday(now: tomorrow))
        let earlier = DayLogModel(environment: environment, day: wake.addingTimeInterval(-86400), now: wake)
        let key = earlier.key
        earlier.dayChanged(now: tomorrow)
        #expect(earlier.key == key)
    }

    // MARK: Forecasts already on screen

    @Test func aCheckInIsNotPairedWithACurveFromBeforeTheNap() async throws {
        let environment = try environment(HeldStore())
        let night = wake.addingTimeInterval(-15 * 3600)
        try environment.manual.add(start: night, end: night.addingTimeInterval(7 * 3600), now: wake)
        let dashboard = Dashboard(environment: environment)
        await dashboard.refresh(now: wake)
        let before = try #require(dashboard.snapshot)
        let checks = AlertnessChecks(environment: environment)
        // A note or an activity changes nothing the curve was made from.
        var note = draft()
        note.timing = .unknown
        try await environment.saveNap(note, now: wake)
        try environment.logEvent(.caffeine, at: wake, now: wake)
        try checks.save(rating: 4, snapshot: before, now: wake)
        #expect(checks.entries.first?.rawAlertness != nil)
        try await environment.saveNap(draft(), now: wake)
        try checks.save(rating: 5, snapshot: before, now: wake)
        #expect(checks.entries.first?.rating == 5 && checks.entries.first?.rawAlertness == nil)
        await dashboard.refresh(now: wake)
        try checks.save(rating: 6, snapshot: dashboard.snapshot, now: wake)
        #expect(checks.entries.first?.rawAlertness != nil)
    }

    @Test func quickActivitiesCanBeUndoneOnlyWhileUnchanged() throws {
        let environment = try environment(HeldStore())
        let first = try environment.logEvent(.caffeine, at: wake, now: wake)
        let second = try environment.logEvent(.caffeine, at: wake, now: wake)
        #expect(first != second)
        let edited = try environment.logEvent(.largeMeal, at: wake, replacing: second, now: wake)
        #expect(throws: JournalError.missing) { try environment.deleteNote(second) }
        try environment.deleteNote(first)
        let context = environment.container.mainContext
        #expect(try context.fetch(FetchDescriptor<JournalRecord>()).map(\.id) == [edited])
    }

    // MARK: Workouts

    @MainActor private final class HeldWorkouts: WorkoutSource {
        var available = true
        var requests: [CheckedContinuation<Void, any Error>] = []
        var reads: [CheckedContinuation<[Workout], any Error>] = []
        func requestRead() async throws { try await withCheckedThrowingContinuation { requests.append($0) } }
        func read(in day: DateInterval) async throws -> [Workout] { try await withCheckedThrowingContinuation { reads.append($0) } }
        func wait(_ ready: () -> Bool) async { while !ready() { await Task.yield() } }
    }

    @Test func lateWorkoutAnswersAreDropped() async throws {
        let source = HeldWorkouts()
        let log = WorkoutLog(source: source)
        let run = Workout(id: UUID(), start: wake.addingTimeInterval(-3600), end: wake, activity: "Run")

        // Permission that arrives after the screen closed turns nothing on, and an error then isn't shown later.
        for failing in [false, true] {
            let asking = Task { await log.enable() }
            await source.wait { !source.requests.isEmpty }
            log.leave()
            if failing { source.requests.removeFirst().resume(throwing: Unreadable()) } else { source.requests.removeFirst().resume() }
            await asking.value
            #expect(!log.enabled && log.problem == nil)
        }
        let asking = Task { await log.enable() }
        await source.wait { !source.requests.isEmpty }
        source.requests.removeFirst().resume()
        await asking.value
        #expect(log.enabled)

        // Two dates in quick succession, answered in the wrong order.
        let first = Task { await log.load(day: wake.addingTimeInterval(-86400), now: wake) }
        await source.wait { source.reads.count == 1 }
        let second = Task { await log.load(day: wake, now: wake) }
        await source.wait { source.reads.count == 2 }
        source.reads.removeLast().resume(returning: [run, run])
        await second.value
        source.reads.removeFirst().resume(throwing: Unreadable())
        await first.value
        #expect(log.entries == [run] && log.problem == nil && !log.foundNothing)

        // Turned off while a read is under way.
        let third = Task { await log.load(day: wake, now: wake) }
        await source.wait { source.reads.count == 1 }
        log.disable()
        source.reads.removeFirst().resume(returning: [run])
        await third.value
        #expect(log.entries.isEmpty && !log.enabled)
        await log.load(day: wake, now: wake)
        #expect(source.reads.isEmpty)
    }

    @Test func aFailedWorkoutReadIsNotAnEmptyDay() async throws {
        let source = HeldWorkouts()
        let log = WorkoutLog(source: source)
        let asking = Task { await log.enable() }
        await source.wait { !source.requests.isEmpty }
        source.requests.removeFirst().resume()
        await asking.value
        for (failing, found) in [(true, false), (false, true)] {
            let load = Task { await log.load(day: wake, now: wake) }
            await source.wait { !source.reads.isEmpty }
            if failing { source.reads.removeFirst().resume(throwing: Unreadable()) } else { source.reads.removeFirst().resume(returning: []) }
            await load.value
            #expect(log.foundNothing == found)
            #expect((log.problem != nil) == failing)
        }
    }
}

private struct Unreadable: Error {}
