import CoreMotion
import Foundation
import SwiftData
import Testing
import SleepScience
@testable import Sleep

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/New_York")!
    return c
}()
private func date(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 5, day: d, hour: h, minute: m))!
}

/// The user refuses the permission prompt that the first query shows.
@MainActor private final class ThrowingMotion: MotionHistoryProvider {
    var isAvailable = true
    var authorization = MotionAuthorization.notDetermined
    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        authorization = .denied
        throw NSError(domain: CMErrorDomain, code: Int(CMErrorMotionActivityNotAuthorized.rawValue))
    }
    func steps(in interval: DateInterval) async throws -> [StepSlice] { [] }
}

/// Runs `onSteps` once, partway through a detection run.
@MainActor private final class InterruptedMotion: MotionHistoryProvider {
    let isAvailable = true
    let authorization = MotionAuthorization.authorized
    var onSteps: (() -> Void)?
    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        [MotionRecord(start: date(8, 8), isStill: false), MotionRecord(start: date(8, 23), isStill: true),
         MotionRecord(start: date(9, 7), isStill: false)]
    }
    func steps(in interval: DateInterval) async throws -> [StepSlice] {
        onSteps?()
        onSteps = nil
        return []
    }
}

@MainActor struct DetectionRegressionTests {
    @Test func stretchEndingBeforeMidnightIsStoredOnce() async throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        let motion = FakeMotionHistoryProvider(history: [
            MotionRecord(start: date(7, 8), isStill: false), MotionRecord(start: date(7, 23), isStill: true),
            MotionRecord(start: date(8, 7), isStill: false), MotionRecord(start: date(8, 22), isStill: true),
            MotionRecord(start: date(8, 23, 45), isStill: false)])
        let service = NightDetectionService(provider: motion, manualStore: store, combined: CombinedSleepStore([store]))
        try await service.run(now: date(8, 15), calendar: cal)  // the night ending 8 May is now final
        for minute in [10, 20, 30] { try await service.run(now: date(9, 0, minute), calendar: cal) }
        #expect(try store.entries().map(\.start) == [date(8, 22), date(7, 23)])
        // Once the real night is over it replaces the evening stretch.
        motion.history += [MotionRecord(start: date(9, 1), isStill: true), MotionRecord(start: date(9, 8), isStill: false)]
        try await service.run(now: date(9, 15), calendar: cal)
        #expect(try store.entries().map(\.start) == [date(9, 1), date(7, 23)])
    }

    @Test func denyingThePromptStillShowsEntries() async throws {
        let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: ThrowingMotion())
        try env.manual.add(start: .now.addingTimeInterval(-9 * 3600), end: .now.addingTimeInterval(-3600))
        let model = SleepDataViewModel(env: env)
        await model.load()
        #expect(model.motionAuthorization == .notDetermined)
        await model.requestMotionAccess()
        #expect(model.motionAuthorization == .denied)
        #expect(model.entries.count == 1)
        #expect(model.errorMessage == nil)
    }

    @Test func editHeldAcrossReDetectionIsKept() async throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        let motion = FakeMotionHistoryProvider(history: [
            MotionRecord(start: date(8, 8), isStill: false), MotionRecord(start: date(8, 23), isStill: true),
            MotionRecord(start: date(9, 7), isStill: false)])
        let service = NightDetectionService(provider: motion, manualStore: store, combined: CombinedSleepStore([store]))
        try await service.run(now: date(9, 8), calendar: cal)
        let open = try #require(try store.entries().first)   // the editor sheet holds this
        try await service.run(now: date(9, 8, 5), calendar: cal)  // app comes back to the foreground
        try store.update(open, start: date(8, 22, 30), end: date(9, 6, 45))
        #expect(try store.entries().map(\.start) == [date(8, 22, 30)])
        #expect(try store.entries().map(\.origin) == [.typed])
    }

    @Test func correctionMadeWhileDetectionRunsWins() async throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        let motion = InterruptedMotion()
        motion.onSteps = { _ = try? store.add(start: date(8, 22, 30), end: date(9, 6, 45)) }
        try await NightDetectionService(provider: motion, manualStore: store, combined: CombinedSleepStore([store]))
            .run(now: date(9, 8), calendar: cal)
        #expect(try store.entries().map(\.origin) == [.typed])
    }
}

@MainActor struct TrackingCheckTests {
    let day = date(9, 0)
    let now = date(9, 16)
    let diary = DateInterval(start: date(8, 23, 10), end: date(9, 7, 20))

    @Test func comparisonSurvivesRelaunchWithoutAffectingSleep() async throws {
        let motion = FakeMotionHistoryProvider(history: [
            MotionRecord(start: date(8, 22), state: .moving),
            MotionRecord(start: date(8, 23), state: .still),
            MotionRecord(start: date(9, 7), state: .moving)])
        let env = AppEnvironment.preview(.empty, motion: motion)
        let model = TrackingChecks(environment: env, calendar: cal)
        env.settings().fallAsleepMinutes = 30
        try env.manual.add(start: date(8, 22), end: date(9, 6))
        try await model.save(day: day, diary: diary, now: now)
        #expect(model.comparison.bedtime?.meanSignedMinutes == -10)
        #expect(model.comparison.riseTime?.meanSignedMinutes == -20)
        #expect(!model.availableNights(now: now).contains(day))
        await #expect(throws: TrackingChecks.Failure.duplicate) {
            try await model.save(day: day, diary: nil, now: now)
        }

        let reopened = TrackingChecks(environment: env, calendar: cal)
        try reopened.load()
        let check = try #require(reopened.checks.first)
        motion.history = []
        motion.authorization = .denied
        try await reopened.save(day: day, diary: nil, editing: check, now: date(24, 16))
        #expect(reopened.comparison.falseIntervals == 1)
        #expect(reopened.comparison.pairs == 0)
        #expect(check.phoneStart == date(8, 23))
        try reopened.remove(check)
        #expect(reopened.checks.isEmpty)
        #expect(try env.manual.entries().map(\.start) == [date(8, 22)])
    }

    @Test func missingZeroAndDeniedAreDifferent() async throws {
        let motion = FakeMotionHistoryProvider()
        let env = AppEnvironment.preview(.empty, motion: motion)
        let model = TrackingChecks(environment: env, calendar: cal)
        motion.authorization = .denied
        await #expect(throws: TrackingChecks.Failure.unavailable) {
            try await model.save(day: day, diary: diary, now: now)
        }
        #expect(model.checks.isEmpty)
        motion.authorization = .authorized
        try await model.save(day: day, diary: diary, now: now)
        #expect(model.comparison.missing == 1)
        motion.history = [MotionRecord(start: date(7, 12), state: .moving)]
        try await model.save(day: date(8, 0), diary: DateInterval(start: date(7, 23), end: date(8, 7)), now: now)
        #expect(model.comparison.falseZeros == 1)
        #expect(model.comparison.nights == 2)
        #expect(model.comparison.bedtime == nil)
        #expect(try env.manual.entries().isEmpty)
    }

    @Test func onlyClosedNightsAndMatchingDiaryDatesAreEligible() async throws {
        let model = TrackingChecks(environment: .preview(.empty), calendar: cal)
        #expect(!model.completedNights(now: date(9, 13, 59)).contains(day))
        #expect(model.completedNights(now: date(9, 14)).contains(day))
        #expect(!model.completedNights(now: date(9, 19)).contains(date(3, 0)))
        await #expect(throws: TrackingChecks.Failure.outsideHistory) {
            try await model.save(day: day, diary: diary, now: date(9, 13))
        }
        await #expect(throws: TrackingChecks.Failure.wrongDates) {
            try await model.save(day: date(8, 0), diary: diary, now: now)
        }
    }
}

extension TrackingCheckTests {
    @Test func addingComparisonsPreservesExistingStoreAndReopensWithDiary() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Sleep.store")
        do {
            let original = Schema([SleepEntry.self, NoSleepMark.self, DetectionSuppression.self, AppSettings.self])
            let store = try ModelContainer(for: original, configurations: ModelConfiguration(schema: original, url: file))
            store.mainContext.insert(AppSettings(sleepNeedHours: 8.25))
            try ManualSleepStore(container: store, calendar: { cal }).add(start: diary.start, end: diary.end)
        }
        func open() throws -> AppEnvironment {
            let schema = Persistence.schema
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: file))
            return AppEnvironment(container: store, healthKit: nil, motion: FakeMotionHistoryProvider())
        }
        do {
            let environment = try open()
            let model = TrackingChecks(environment: environment, calendar: cal)
            try model.load()
            #expect(model.checks.isEmpty)
            #expect(environment.settings().sleepNeedHours == 8.25)
            #expect(try environment.wakePreferences() == .init())
            try environment.saveWakePreferences(.init(fixedWake: ClockTime(hour: 8, minute: 15)))
            #expect(try environment.manual.entries().first?.interval == diary)
            try await model.save(day: day, diary: diary, now: now)
        }
        let environment = try open()
        let model = TrackingChecks(environment: environment, calendar: cal)
        try model.load()
        #expect(model.checks.first?.diary == diary)
        #expect(model.comparison.missing == 1)
        #expect(try environment.wakePreferences().fixedWake == ClockTime(hour: 8, minute: 15))
        #expect(try environment.manual.entries().count == 1)
    }
}

@Test @MainActor func changingWakeGoalsDoesNotChangeObservedSleepOrPredictions() async throws {
    let environment = AppEnvironment.preview(.regular)
    let dashboard = Dashboard(environment: environment)
    let now = Date.now
    await dashboard.refresh(now: now)
    let before = try #require(dashboard.snapshot)
    let selected = SleepPlan.Preferences(fixedWake: ClockTime(hour: 6, minute: 30),
                                         weekdayWakes: [7: ClockTime(hour: 9, minute: 0)])
    try environment.saveWakePreferences(selected)
    await dashboard.refresh(now: now)
    let after = try #require(dashboard.snapshot)
    #expect(after.preferences == selected)
    #expect(after.plan.week(selected).filter { $0.source == .weekday }.count == 1)
    #expect(after.forecast?.curve == before.forecast?.curve)
    #expect(after.ledger.balanceHours == before.ledger.balanceHours)
    #expect(try environment.manual.entries().isEmpty)
    try environment.saveWakePreferences(.init(fixedWake: ClockTime(hour: 7, minute: 15)))
    #expect(try environment.wakePreferences().weekdayWakes.isEmpty)
    #expect(try environment.wakePreferences().fixedWake?.minute == 15)
    try environment.saveWakePreferences(.init())
    #expect(try environment.wakePreferences() == .init())
}

@MainActor private final class OptInMotion: MotionHistoryProvider {
    let isAvailable = true
    var authorization = MotionAuthorization.notDetermined
    var queries = 0
    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        queries += 1
        authorization = .authorized
        return []
    }
    func steps(in interval: DateInterval) async throws -> [StepSlice] { [] }
}

@Test @MainActor func onlyAnExplicitChoiceCanStartMotionAccess() async throws {
    let motion = OptInMotion()
    let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion)
    let model = SleepDataViewModel(env: env)
    try await env.runDetection()
    await model.load()
    #expect(motion.queries == 0)
    #expect(model.lastDetectionRun == nil)
    await model.requestMotionAccess()
    #expect(model.motionAuthorization == .authorized)
    #expect(model.lastDetectionRun != nil)
    #expect(motion.queries == 2)
    try await env.runDetection()
    #expect(motion.queries == 3)
    #expect(try env.manual.entries().isEmpty)
}

@Test @MainActor func setupSavesGoalAndFallbackWithoutInventingASleepEntry() async throws {
    let env = AppEnvironment.preview(.empty)
    let dashboard = Dashboard(environment: env)
    await dashboard.refresh()
    let prefs = SleepPlan.Preferences(usualWake: ClockTime(hour: 9, minute: 20))
    try env.saveWakePreferences(prefs, targetHours: 8.5)
    await dashboard.refresh()
    let data = try #require(dashboard.snapshot)
    #expect(data.preferences == prefs)
    #expect(data.plan.targetHours == 8.5)
    #expect(data.plan.week(data.preferences).first?.source == .usual)
    #expect(data.recorded.isEmpty)
    #expect(data.forecast == nil)
    #expect(data.ledger.daysWithoutData == 14)
    try env.saveWakePreferences(.init())
    #expect(try env.wakePreferences() == .init())
    #expect(env.settings().sleepNeedHours == 8.5)
}

@MainActor private final class SuspendedMotion: MotionHistoryProvider {
    let isAvailable = true
    let authorization = MotionAuthorization.authorized
    var queries = 0
    var resume: CheckedContinuation<Void, Never>?

    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        queries += 1
        if queries == 1 { await withCheckedContinuation { resume = $0 } }
        return []
    }
    func steps(in interval: DateInterval) async throws -> [StepSlice] { [] }
}

@Test @MainActor func simultaneousSetupAndForegroundReadsShareOnePass() async throws {
    let motion = SuspendedMotion()
    let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion)
    let first = Task { try await env.runDetection() }
    let deadline = ContinuousClock.now + .seconds(5)
    while motion.resume == nil && ContinuousClock.now < deadline { await Task.yield() }
    try #require(motion.resume != nil)
    Task { motion.resume?.resume() }
    try await env.runDetection()
    try await first.value
    #expect(motion.queries == 1)
    try await env.runDetection()
    #expect(motion.queries == 2)
}

@MainActor struct AlertnessCheckTests {
    private let now = date(9, 13, 20)

    private func snapshot(hours: Double = 8) -> Dashboard.Snapshot {
        let fixture = FixtureSleepStore(.regular, endingOn: now, calendar: cal)
        let history = SleepHistoryView(records: fixture.allRecords(), firstDay: cal.date(byAdding: .day, value: -20, to: now)!,
                                       lastDay: now, calendar: cal)
        return Dashboard.Snapshot(history, need: hours, now: now, calendar: cal)
    }

    @Test func frozenForecastSurvivesTargetChangeAndDatabaseUpgrade() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Sleep.store")
        func open(_ schema: Schema) throws -> AppEnvironment {
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: file))
            return AppEnvironment(container: container, healthKit: nil, motion: FakeMotionHistoryProvider())
        }
        let original = try #require(snapshot().forecast?.nowPercent)
        do {
            let old = try open(Schema([SleepEntry.self, NoSleepMark.self, DetectionSuppression.self,
                                       AppSettings.self, TrackingCheck.self, WakePreference.self]))
            try old.saveWakePreferences(.init(usualWake: ClockTime(hour: 8, minute: 45)), targetHours: 8)
            try old.manual.add(start: date(8, 23), end: date(9, 7))
        }
        do {
            let env = try open(Persistence.schema)
            let model = AlertnessChecks(environment: env)
            try model.load()
            #expect(model.entries.isEmpty)
            try model.save(rating: 6, snapshot: snapshot(), now: now, calendar: cal)
            try env.saveWakePreferences(env.wakePreferences(), targetHours: 9.5)
            #expect(snapshot(hours: 9.5).forecast?.nowPercent != original)
        }
        let env = try open(Persistence.schema)
        let model = AlertnessChecks(environment: env)
        try model.load()
        let entry = try #require(model.entries.first)
        #expect(entry.restedFraction == original)
        #expect(entry.rating == 6)
        #expect(entry.zone == cal.timeZone.identifier)
        #expect(entry.recordedAt == now)
        try model.remove(entry)
        try model.load()
        #expect(model.entries.isEmpty)
        #expect(try env.manual.entries().count == 1)
        #expect(try env.wakePreferences().usualWake?.minute == 45)
        #expect(env.settings().sleepNeedHours == 9.5)
    }

    @Test func missingOrStaleSnapshotsCannotBeBackfilled() throws {
        let env = AppEnvironment.preview(.empty)
        let model = AlertnessChecks(environment: env)
        try model.save(rating: 1, snapshot: nil, now: now, calendar: cal)
        try model.save(rating: 9, snapshot: snapshot(), now: now.addingTimeInterval(301), calendar: cal)
        var other = cal
        other.timeZone = TimeZone(identifier: "Europe/London")!
        try model.save(rating: 4, snapshot: snapshot(), now: now, calendar: other)
        try model.save(rating: 3, snapshot: snapshot(), now: now.addingTimeInterval(-1), calendar: cal)
        try model.load()
        #expect(model.summary.missing == 4)
        #expect(model.entries.allSatisfy { $0.restedFraction == nil })
        #expect(throws: AlertnessChecks.Failure.invalidRating) {
            try model.save(rating: 10, snapshot: nil, now: now, calendar: cal)
        }
        #expect(try env.manual.entries().isEmpty)
    }

    @Test func changingTargetsOrAllowancesBreaksThePair() throws {
        let env = AppEnvironment.preview(.empty)
        let model = AlertnessChecks(environment: env)
        let fixture = FixtureSleepStore(.regular, endingOn: now, calendar: cal)
        let history = SleepHistoryView(records: fixture.allRecords(), firstDay: cal.date(byAdding: .day, value: -20, to: now)!,
                                       lastDay: now, calendar: cal)
        for (index, target, allowance) in [(0, 8.0, 0), (1, 9.0, 0), (2, 9.0, 15), (3, 9.0, 15)] {
            let instant = now.addingTimeInterval(Double(index) * 600)
            let snapshot = Dashboard.Snapshot(history, need: target, now: instant, calendar: cal, allowanceMinutes: allowance)
            try model.save(rating: 6 - index, snapshot: snapshot, now: instant, calendar: cal)
        }
        try model.load()
        #expect(model.summary.settingsChanges == 2)
        #expect(model.summary.pairs == 1)
    }

    @Test func pairedRatingsDoNotChangeSleepOrPedometerPermissions() throws {
        let motion = OptInMotion()
        let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion)
        let model = AlertnessChecks(environment: env)
        let snapshot = snapshot()
        try model.save(rating: 4, snapshot: snapshot, now: now, calendar: cal)
        try model.save(rating: 2, snapshot: snapshot, now: now.addingTimeInterval(300), calendar: cal)
        #expect(model.summary.pairs == 1)
        #expect(model.summary.forecast.matched == 1)
        #expect(motion.queries == 0)
        #expect(try env.manual.entries().isEmpty)
    }
}
