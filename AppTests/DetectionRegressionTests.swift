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
    var authorization = MotionAuthorization.authorized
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
    @Test func skippedMidnightKeepsDiaryAndDetectionKeysAligned() async throws {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        func morning(_ d: Int, _ hour: Int) -> Date {
            local.date(from: DateComponents(year: 2026, month: 9, day: d, hour: hour))!
        }
        let now = morning(6, 17)
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { local })
        let range = try await CombinedSleepStore([store]).records(days: 3, endingAt: now, calendar: local)
        #expect(range.firstDay == morning(4, 0))
        let checks = TrackingChecks(environment: .preview(.empty), calendar: local)
        let dates = checks.completedNights(now: now)
        #expect(dates.first == morning(6, 1))
        #expect(dates.contains(morning(5, 0)))
        #expect(dates.allSatisfy { $0 == local.startOfDay(for: $0) })
        try await checks.save(day: morning(5, 0), diary: nil, now: now)
        #expect(!checks.availableNights(now: now).contains(morning(5, 0)))

        // A provisional evening stretch ends on the short day. Updating
        // the following morning must replace it, even though 00:00 exists again.
        let next = morning(7, 0)
        let evening = DateInterval(start: morning(6, 19), end: morning(6, 23))
        let night = DateInterval(start: morning(7, 1), end: morning(7, 8))
        try store.store(.night(evening), nightEndingOn: next, final: false, now: next)
        try store.store(.night(night), nightEndingOn: next, final: true, now: morning(7, 15))
        #expect(try store.entries().compactMap(\.interval) == [night])
        try store.markNoSleep(nightEndingOn: now)
        let after = try store.currentRecords(in: DateInterval(start: next, duration: 1800))
        #expect(after.noSleepDays.isEmpty)
    }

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

    // MARK: Deciding recent nights again after a rule change

    /// Nights of May 8 and 9, 23:00–07:00 in the phone's history.
    private var twoNights: [MotionRecord] {
        [MotionRecord(start: date(7, 8), isStill: false), MotionRecord(start: date(7, 23), isStill: true),
         MotionRecord(start: date(8, 7), isStill: false), MotionRecord(start: date(8, 23), isStill: true),
         MotionRecord(start: date(9, 7), isStill: false)]
    }

    private func oldResult(_ store: ManualSleepStore, _ day: Int) throws {
        // What an earlier rule left behind: a final night that is far too short.
        try store.store(.night(DateInterval(start: date(day, 4), end: date(day, 6))), nightEndingOn: date(day, 0),
                        final: true, now: date(day, 15))
    }

    @Test func aNewRuleReplacesOldDetectionsButNotTypedNights() async throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        let service = NightDetectionService(provider: FakeMotionHistoryProvider(history: twoNights), manualStore: store,
                                            combined: CombinedSleepStore([store]))
        try oldResult(store, 8)
        try store.add(start: date(8, 22, 30), end: date(9, 6, 45))

        try await service.run(now: date(9, 15), calendar: cal)
        #expect(try store.entries().compactMap(\.interval).contains(DateInterval(start: date(8, 4), end: date(8, 6))))

        try await service.run(now: date(9, 15), calendar: cal, redecide: true)
        let nights = try store.entries().sorted { $0.start < $1.start }
        #expect(nights.map(\.start) == [date(7, 23), date(8, 22, 30)])
        #expect(nights.map(\.origin) == [.motionDetected, .typed])
        #expect(nights.first?.detectionFinal == true)
    }

    @Test func aNewRuleLeavesNightsItCannotSeeInFull() async throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        // The window for May 8 opened more than seven days before this, so part of its history has expired.
        let now = date(14, 20)
        let service = NightDetectionService(provider: FakeMotionHistoryProvider(history: twoNights), manualStore: store,
                                            combined: CombinedSleepStore([store]))
        try oldResult(store, 8)
        try await service.run(now: now, calendar: cal, redecide: true)
        #expect(try store.entries().compactMap(\.interval).contains(DateInterval(start: date(8, 4), end: date(8, 6))))

        // History that has gone missing is no reason to drop a night either.
        let empty = NightDetectionService(provider: FakeMotionHistoryProvider(history: [MotionRecord(start: date(9, 13), isStill: false)]),
                                          manualStore: store, combined: CombinedSleepStore([store]))
        try oldResult(store, 9)
        try await empty.run(now: date(9, 15), calendar: cal, redecide: true)
        #expect(try store.entries().compactMap(\.interval).contains(DateInterval(start: date(9, 4), end: date(9, 6))))
    }

    @Test func theRuleIsRecordedOnceNightsAreDecided() async throws {
        let env = AppEnvironment.preview(.empty)
        #expect(env.settings().detectionRule == 0)
        try await env.runDetection()
        #expect(env.settings().detectionRule == NightDetector.ruleVersion)
    }

    @Test func correctionMadeWhileDetectionRunsWins() async throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        let motion = InterruptedMotion()
        motion.onSteps = { _ = try? store.add(start: date(8, 22, 30), end: date(9, 6, 45)) }
        try await NightDetectionService(provider: motion, manualStore: store, combined: CombinedSleepStore([store]))
            .run(now: date(9, 8), calendar: cal)
        #expect(try store.entries().map(\.origin) == [.typed])
    }

    @Test func revokingAccessDuringStepsCannotWriteANightOrZero() async throws {
        let store = ManualSleepStore(container: Persistence.inMemory(), calendar: { cal })
        let motion = InterruptedMotion()
        motion.onSteps = { motion.authorization = .denied }
        try await NightDetectionService(provider: motion, manualStore: store, combined: CombinedSleepStore([store]))
            .run(now: date(10, 15), calendar: cal)
        #expect(try store.entries().isEmpty)
        #expect(try store.detectedNoSleepDays().isEmpty)
    }
}

// Preserve the old entity name and fields to test an actual schema upgrade.
private enum SingleReplaySchema {
    @Model final class TrackingCheck {
        @Attribute(.unique) var nightID: String
        var day: Date
        var zone: String
        var diaryStart: Date?
        var diaryEnd: Date?
        var phoneStart: Date?
        var phoneEnd: Date?
        var detectedZero: Bool

        init() {
            nightID = "2026-05-08"
            day = date(8, 0)
            zone = cal.timeZone.identifier
            diaryStart = date(7, 23)
            diaryEnd = date(8, 7)
            phoneStart = date(7, 22)
            phoneEnd = date(8, 7)
            detectedZero = false
        }
    }
}

@MainActor private final class ReplayMotion: MotionHistoryProvider {
    let isAvailable = true
    var authorization = MotionAuthorization.authorized
    var activityQueries = 0
    var stepQueries = 0

    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        activityQueries += 1
        return [MotionRecord(start: date(8, 18), state: .moving),
                MotionRecord(start: date(8, 23), state: .still),
                MotionRecord(start: date(9, 7), state: .moving)]
    }

    func steps(in interval: DateInterval) async throws -> [StepSlice] {
        stepQueries += 1
        // This fixture needs an actual interruption even when activity stays stationary.
        return (0..<6).map { StepSlice(interval: DateInterval(start: date(9, 3, $0 * 5), duration: 300), steps: 2) }
    }
}

@MainActor struct TrackingCheckTests {
    let day = date(9, 0)
    let now = date(9, 16)
    let diary = DateInterval(start: date(8, 23, 10), end: date(9, 7, 20))

    @Test func olderComparisonsSurviveUpgradeAndPairedReplaysStayFrozen() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Sleep.store")
        func open(_ schema: Schema) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: file))
        }
        do {
            let original = try open(Schema([SleepEntry.self, NoSleepMark.self, DetectionSuppression.self, AppSettings.self,
                                            SingleReplaySchema.TrackingCheck.self, WakePreference.self, AlertnessCheck.self]))
            original.mainContext.insert(SingleReplaySchema.TrackingCheck())
            try original.mainContext.save()
        }
        let motion = ReplayMotion()
        do {
            let env = AppEnvironment(container: try open(Persistence.schema), healthKit: nil, motion: motion)
            let model = TrackingChecks(environment: env, calendar: cal)
            try model.load()
            #expect(model.comparison.duration?.meanSignedMinutes == 60)
            #expect(model.interruptions.singleReplays == 1)
            #expect(model.interruptions.nights == 0)
            try await model.save(day: day, diary: diary, now: now)
            #expect(model.comparison.pairs == 2)
            #expect(model.interruptions.pairs == 1)
            #expect(model.interruptions.matchedStandard.duration?.meanSignedMinutes == -250)
            #expect(model.interruptions.matchedLongerGap.duration?.meanSignedMinutes == -10)
        }
        motion.authorization = .denied
        let env = AppEnvironment(container: try open(Persistence.schema), healthKit: nil, motion: motion)
        let model = TrackingChecks(environment: env, calendar: cal)
        try model.load()
        let paired = try #require(model.checks.first)
        #expect(paired.phone == .interval(DateInterval(start: date(8, 23), end: date(9, 3))))
        #expect(paired.longerGap == .interval(DateInterval(start: date(8, 23), end: date(9, 7))))
        try await model.save(day: day, diary: nil, editing: paired, now: now)
        #expect(model.interruptions.pairs == 0)
        #expect(model.interruptions.standard.falseIntervals == 1)
        #expect(model.interruptions.longerGap.falseIntervals == 1)
        #expect(model.interruptions.differingResults == 1)
        try model.remove(paired)
        try model.load()
        #expect(model.interruptions.nights == 0)
        #expect(model.interruptions.singleReplays == 1)
        #expect(model.comparison.duration?.meanSignedMinutes == 60)
        #expect(motion.activityQueries == 1 && motion.stepQueries == 1)
        #expect(try env.manual.entries().isEmpty)
        #expect(try env.manual.detectedNoSleepDays().isEmpty)
    }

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
        #expect(model.interruptions.longerGap.missing == 1)
        motion.history = [MotionRecord(start: date(7, 12), state: .moving)]
        try await model.save(day: date(8, 0), diary: DateInterval(start: date(7, 23), end: date(8, 7)), now: now)
        #expect(model.comparison.falseZeros == 1)
        #expect(model.interruptions.longerGap.falseZeros == 1)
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
    var noSamples = false
    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        queries += 1
        authorization = .authorized
        if noSamples { throw NSError(domain: CMErrorDomain, code: Int(CMErrorUnknown.rawValue)) }
        return []
    }
    func steps(in interval: DateInterval) async throws -> [StepSlice] { [] }
}

@Test @MainActor func noRecentSampleDoesNotUndoAuthorizationOrReportASuccessfulRead() async throws {
    let motion = OptInMotion()
    motion.noSamples = true
    let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion)
    let model = SleepDataViewModel(env: env)
    await model.requestMotionAccess()
    #expect(model.motionAuthorization == .authorized)
    #expect(model.errorMessage == nil)
    #expect(model.lastDetectionRun == nil)
    #expect(try env.manual.detectedNoSleepDays().isEmpty)

    motion.noSamples = false
    await model.load(now: date(9, 15))
    #expect(model.lastDetectionRun == date(9, 15))
    motion.noSamples = true
    await model.load(now: date(9, 16))
    #expect(model.lastDetectionRun == date(9, 15))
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
    try env.saveWakePreferences(prefs, answers: SetupAnswers(targetHours: 8.5))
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

    private func snapshot(hours: Double = 8, type: IngreCircadianType? = nil) -> Dashboard.Snapshot {
        let fixture = FixtureSleepStore(.regular, endingOn: now, calendar: cal)
        let history = SleepHistoryView(records: fixture.allRecords(), firstDay: cal.date(byAdding: .day, value: -20, to: now)!,
                                       lastDay: now, calendar: cal)
        return Dashboard.Snapshot(history, need: hours, now: now, calendar: cal, circadianType: type)
    }

    @Test func pairedForecastsSurviveReloadAndDeletion() throws {
        let env = AppEnvironment.preview(.empty)
        let checks = AlertnessChecks(environment: env)
        let data = snapshot(type: .evening)
        try checks.save(rating: 3, snapshot: data, now: now, calendar: cal)
        try checks.save(rating: 6, snapshot: data, now: now.addingTimeInterval(300), calendar: cal)
        let reloaded = AlertnessChecks(environment: env)
        try reloaded.load()
        #expect(reloaded.summary.pairedClocks == 1)
        #expect(reloaded.entries.allSatisfy { $0.midpointPrediction != nil })
        let table = try #require(try env.exportFiles().first { $0.name == "alertness-check-ins.csv" }?.table)
        #expect(table.last?.last?.isEmpty == false)
        try reloaded.remove(try #require(reloaded.entries.first))
        #expect(reloaded.summary.pairedClocks == 0)
    }

    @Test func anOpenBedtimeAfterRefreshPreventsPairingButKeepsTheJournal() throws {
        let env = AppEnvironment.preview(.empty)
        let model = AlertnessChecks(environment: env)
        let refreshed = snapshot()
        try env.manual.logBedtime(at: now.addingTimeInterval(10))
        try model.save(rating: 8, snapshot: refreshed, now: now.addingTimeInterval(20), calendar: cal)
        try env.manual.logWakeUp(at: now.addingTimeInterval(180))
        try model.load()
        #expect(model.entries.first?.rating == 8)
        #expect(model.summary.missing == 1)
        #expect(model.entries.first?.rawAlertness == nil)
        #expect(model.entries.first?.restedFraction == nil)
    }

    @Test func savedPredictionsFromBeforeTheHistoryFixStaySeparate() throws {
        let env = AppEnvironment.preview(.empty)
        let model = AlertnessChecks(environment: env)
        let data = snapshot()
        let previous = AlertnessCheck(date: now, calendar: cal, rating: 4,
                                      reading: data.forecast?.checkInReading(at: now, calendar: cal), plan: data.plan)
        previous.modelVersion = "tpm-v1"
        env.container.mainContext.insert(previous)
        try env.container.mainContext.save()
        try model.load()
        try model.save(rating: 3, snapshot: data, now: now.addingTimeInterval(300), calendar: cal)
        try model.load()
        #expect(model.entries.count == 2)
        #expect(model.summary.missing == 0)
        #expect(model.summary.pairs == 0)
        #expect(model.entries.last?.modelVersion == "tpm-v1")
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
            try old.saveWakePreferences(.init(usualWake: ClockTime(hour: 8, minute: 45)), answers: SetupAnswers(targetHours: 8))
            try old.manual.add(start: date(8, 23), end: date(9, 7))
        }
        do {
            let env = try open(Persistence.schema)
            let model = AlertnessChecks(environment: env)
            try model.load()
            #expect(model.entries.isEmpty)
            try model.save(rating: 6, snapshot: snapshot(), now: now, calendar: cal)
            try env.saveWakePreferences(env.wakePreferences(), answers: SetupAnswers(targetHours: 9.5))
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

extension AlertnessCheckTests {
    @Test func changedSettingsInvalidateLiveSnapshotBeforeRefresh() throws {
        let env = AppEnvironment.preview(.empty)
        let model = AlertnessChecks(environment: env)
        var data = snapshot()
        data.handChanges = env.manual.handChanges
        for answers in [SetupAnswers(targetHours: 9), SetupAnswers(fallAsleepMinutes: 15),
                        SetupAnswers(circadianType: .morning), SetupAnswers(targetHours: 8)] {
            try env.saveWakePreferences(.init(), answers: answers)
            try model.save(rating: 4, snapshot: data, now: now, calendar: cal)
        }
        #expect(model.entries.count == 4)
        #expect(model.entries.filter { $0.rawAlertness != nil }.count == 1)
        #expect(model.entries.first?.rawAlertness != nil)
    }

    @Test func overlappingFutureSleepCannotChangeTheCurrentForecast() async throws {
        let env = AppEnvironment.preview(.empty)
        try env.manual.add(start: now.addingTimeInterval(-8 * 3600), end: now)
        try env.manual.add(start: now.addingTimeInterval(-600), end: now.addingTimeInterval(3600))
        let history = try await env.combined.history(days: 14, endingAt: now, calendar: cal)
        #expect(history.episodes.count == 1)
        #expect(history.episodes.first?.end == now)
    }
}

extension AlertnessCheckTests {
    @Test func journalOnlyAnnotatesEligiblePairsAndEditsLeaveForecastsFrozen() throws {
        let env = AppEnvironment.preview(.empty)
        let model = AlertnessChecks(environment: env)
        let data = snapshot()
        try model.save(rating: 3, snapshot: data, now: now, calendar: cal)
        try model.save(rating: 6, snapshot: data, now: now.addingTimeInterval(300), calendar: cal)
        let frozen = model.entries.map(\.rawAlertness)
        _ = try env.logEvent(.exercise, at: now)
        _ = try env.logEvent(.daylight, at: now.addingTimeInterval(300))
        let meal = try env.logEvent(.largeMeal, at: now.addingTimeInterval(180))
        let coffee = try env.logEvent(.caffeine, at: now.addingTimeInterval(60), caffeineMG: 80)
        try model.load()
        #expect(model.journalPairs.first?.events.map(\.id) == [coffee, meal])
        try env.deleteNote(coffee)
        model.refreshJournal()
        #expect(model.journalPairs.first?.events.map(\.id) == [meal])
        #expect(model.entries.map(\.rawAlertness) == frozen)
        try model.remove(try #require(model.entries.first))
        #expect(model.journalPairs.isEmpty)
    }
}
