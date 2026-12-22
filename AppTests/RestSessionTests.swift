import Foundation
import SleepScience
import SwiftData
import Testing
@testable import Sleep

/// A planned rest and its alarm. iOS's alarm list is played by `MemoryAlarms`.
@MainActor
struct RestSessionTests {
    private final class Clock { var now: Date; init(_ now: Date) { self.now = now } }

    private let calendar = Calendar.current
    private let clock: Clock
    private let alarms = MemoryAlarms()
    private let container = Persistence.inMemory()
    private let environment: AppEnvironment
    private var rests: RestKeeper { environment.rests }
    private var now: Date { clock.now }

    init() {
        clock = Clock(Calendar.current.date(from: DateComponents(year: 2036, month: 3, day: 12, hour: 14))!)
        environment = Self.environment(container, alarms)
    }

    private static func environment(_ container: ModelContainer, _ alarms: MemoryAlarms) -> AppEnvironment {
        AppEnvironment(container: container, healthKit: nil, motion: FakeMotionHistoryProvider(), alarms: alarms)
    }

    @discardableResult
    private func start(_ minutes: Int = 25, _ alert: Rest.Alert = .alarm) async throws -> Rest {
        guard case .started(let rest) = try await rests.start(.minutes(minutes), alert: alert, now: { clock.now }) else {
            throw RestError.busy
        }
        return rest
    }

    private func stored() throws -> [Rest] { try ModelContext(container).fetch(FetchDescriptor<RestSession>()).map(\.value) }

    /// What a new launch finds on disk and in iOS's list.
    private func relaunched() -> AppEnvironment {
        let next = Self.environment(container, alarms)
        next.rests.reconcile(now: now)
        return next
    }

    private func expectNoSleep(_ environment: AppEnvironment? = nil) throws {
        let context = ModelContext(container)
        #expect(try context.fetchCount(FetchDescriptor<SleepEntry>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<NoSleepMark>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<DetectionSuppression>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<JournalRecord>()) == 0)
    }

    // MARK: Without an alarm

    @Test func aRestRunsEndsAndIsDismissedWithoutSleep() async throws {
        let rest = try await start(25, .none)
        #expect(rest.plannedEnd == now.addingTimeInterval(1500) && rest.alarm == nil && rest.isRunning(at: now))
        #expect(alarms.requests == 0 && alarms.schedules == 0)
        // A second start changes nothing and says so. A shortcut uses that to leave Clock alone.
        clock.now += 60
        #expect(try await rests.start(.minutes(60), alert: .clock, now: { now }) == .already(rest))
        #expect(throws: RestError.stillRunning) { try rests.dismiss(rest.id, now: now) }
        clock.now = rest.plannedEnd
        #expect(rests.current?.isRunning(at: now) == false)
        try rests.dismiss(rest.id, now: now)
        #expect(rests.current == nil)
        #expect(try stored().isEmpty)
        try expectNoSleep()
    }

    @Test func aRestSurvivesRelaunchAndExpiresQuietly() async throws {
        let rest = try await start(25, .clock)
        #expect(relaunched().rests.current == rest)
        clock.now = rest.plannedEnd.addingTimeInterval(RestKeeper.receiptLife)
        #expect(relaunched().rests.current == rest)
        clock.now += 1
        #expect(relaunched().rests.current == nil)
        #expect(try stored().isEmpty)
        try expectNoSleep()
    }

    @Test func lengthsOutsideTheRangeStartNothing() async throws {
        for plan in [RestPlan.minutes(0), .minutes(-5), .minutes(180), .minutes(.max), .until(now), .until(now.addingTimeInterval(-60)),
                     .until(now.addingTimeInterval(3 * 3600))] {
            await #expect(throws: RestError.length) { try await rests.start(plan, alert: .none, now: { now }) }
        }
        #expect(try stored().isEmpty)
        // Across midnight is fine.
        clock.now = calendar.date(bySettingHour: 23, minute: 50, second: 0, of: now)!
        #expect(try await start(30, .none).plannedEnd == now.addingTimeInterval(1800))
    }

    @Test func bedtimesAndRestsLeaveEachOtherAlone() async throws {
        try environment.manual.logBedtime(at: now)
        await #expect(throws: RestError.openBedtime(now)) { try await rests.start(.minutes(20), alert: .none, now: { now }) }
        #expect(try environment.manual.openEntry()?.start == now)
        _ = try environment.manual.logWakeUp(at: now.addingTimeInterval(60))
        clock.now += 120
        let rest = try await start()
        // An automation logs a bedtime during the rest.
        try environment.manual.logBedtime(at: now.addingTimeInterval(300))
        rests.reconcile(now: now.addingTimeInterval(300))
        #expect(rests.current == rest && alarms.set.keys.contains(rest.id))
    }

    @Test func aClockSetBackStillLetsTheRestEnd() async throws {
        let rest = try await start()
        clock.now = rest.start.addingTimeInterval(-7200)
        #expect(relaunched().rests.current?.isRunning(at: now) == true)
        rests.load()
        try rests.end(rest.id, now: now)
        #expect(rests.current?.endedAt == rest.start && alarms.set.isEmpty)
        try expectNoSleep()
    }

    // MARK: Starting an alarm

    @Test func anAlarmIsSavedSetAndStopped() async throws {
        let rest = try await start()
        #expect(alarms.set == [rest.id: rest.plannedEnd] && rest.alarm == .scheduled && alarms.requests == 1)
        #expect(try stored() == [rest])
        clock.now += 600
        try rests.end(rest.id, now: now)
        #expect(alarms.set.isEmpty)
        #expect(rests.current?.alarm == .gone && rests.current?.endedAt == now)
        // A repeated or late request changes nothing.
        try rests.end(rest.id, now: now.addingTimeInterval(60))
        #expect(rests.current?.endedAt == now)
        let second = try await start(30)
        try rests.end(rest.id, now: now)
        try rests.dismiss(rest.id, now: now)
        #expect(rests.current == second && alarms.set.keys.contains(second.id) && alarms.requests == 1)
        try expectNoSleep()
    }

    @Test func alarmsTurnedOffStartNothing() async throws {
        let earlier = try await start(5, .none)
        clock.now = earlier.plannedEnd
        alarms.answer = .denied
        await #expect(throws: RestError.alarmsOff) { try await rests.start(.minutes(20), alert: .alarm, now: { now }) }
        #expect(rests.current == earlier && alarms.schedules == 0)
        #expect(try stored() == [earlier])
        // The offered alternative works.
        #expect(try await start(20, .none).alarm == nil)
    }

    @Test func theTimeSpentAtThePromptIsNotTakenFromTheRest() async throws {
        alarms.whileAsking = { [clock] in clock.now += 90 }
        let rest = try await start(20)
        #expect(rest.start == now && rest.plannedEnd == now.addingTimeInterval(1200))
        // An end that passed while the prompt was up is refused.
        try rests.end(rest.id, now: now)
        alarms.access = .undecided
        let soon = now.addingTimeInterval(60)
        await #expect(throws: RestError.length) { try await rests.start(.until(soon), alert: .alarm, now: { now }) }
        #expect(alarms.schedules == 1)
    }

    @Test func aBedtimeLoggedAtThePromptWins() async throws {
        alarms.whileAsking = { [environment, clock] in _ = try? environment.manual.logBedtime(at: clock.now) }
        await #expect(throws: RestError.openBedtime(now)) { try await rests.start(.minutes(20), alert: .alarm, now: { now }) }
        #expect(alarms.schedules == 0 && rests.current == nil)
    }

    @Test func onlyOneStartRunsAtATime() async throws {
        var second: (any Error)?
        alarms.whileScheduling = { [rests, clock] in
            do { _ = try await rests.start(.minutes(10), alert: .none, now: { clock.now }) } catch { second = error }
            // Coming back to the app in the middle must not call the alarm missing.
            rests.reconcile(now: clock.now)
        }
        let rest = try await start()
        #expect(second as? RestError == .busy && rest.alarm == .scheduled && alarms.set.count == 1)
    }

    @Test(arguments: [RestError.alarmLimit, .alarmFailed])
    func aRefusedAlarmPutsTheLastRestBack(_ failure: RestError) async throws {
        let earlier = try await start(5, .none)
        clock.now = earlier.plannedEnd
        alarms.scheduleFailure = failure == .alarmLimit ? failure : MemoryAlarms.Failure()
        await #expect(throws: failure) { try await rests.start(.minutes(20), alert: .alarm, now: { now }) }
        #expect(rests.current == earlier)
        #expect(try stored() == [earlier])
    }

    @Test func anAlarmSetDespiteAnErrorCounts() async throws {
        alarms.scheduleFailure = MemoryAlarms.Failure()
        alarms.failsLate = true
        let rest = try await start()
        #expect(rest.alarm == .scheduled && alarms.set.keys.contains(rest.id))
    }

    @Test func anUnknownResultKeepsTheOnlyHandle() async throws {
        alarms.scheduleFailure = MemoryAlarms.Failure()
        alarms.failsLate = true
        alarms.listFails = true
        await #expect(throws: RestError.alarmMayStillSound) { try await rests.start(.minutes(20), alert: .alarm, now: { now }) }
        let rest = try #require(rests.current)
        #expect(rest.alarm == .scheduling && rests.isUnsure)
        // Another start would lose track of it. This one is still running, so nothing new is set.
        #expect(try await rests.start(.minutes(5), alert: .alarm, now: { now }) == .already(rest))
        #expect(alarms.schedules == 1)
        alarms.listFails = false
        rests.reconcile(now: now)
        #expect(rests.current?.alarm == .scheduled && !rests.isUnsure)
    }

    @Test func aSaveThatFailsFirstSetsNoAlarm() async throws {
        environment.saveContext = { _ in throw MemoryAlarms.Failure() }
        await #expect(throws: MemoryAlarms.Failure.self) { try await rests.start(.minutes(20), alert: .alarm, now: { now }) }
        #expect(alarms.schedules == 0 && rests.current == nil)
        #expect(try stored().isEmpty)
    }

    @Test func aSaveThatFailsAfterwardsIsSettledByTheNextLaunch() async throws {
        var saves = 0
        environment.saveContext = { context in
            saves += 1
            if saves > 1 { throw MemoryAlarms.Failure() }
            try context.save()
        }
        let rest = try await start()
        #expect(rest.alarm == .scheduled)
        #expect(try stored().map(\.alarm) == [.scheduling])
        #expect(relaunched().rests.current?.alarm == .scheduled)
        #expect(try stored().map(\.alarm) == [.scheduled])
    }

    /// Closed at each point between two steps: what is on disk, whether iOS has the alarm, and what the next launch says.
    @Test(arguments: [(Rest.AlarmState.scheduling, true, Rest.AlarmState.scheduled), (.scheduling, false, .gone),
                      (.scheduled, true, .scheduled), (.scheduled, false, .gone), (.clearing, true, .gone), (.clearing, false, .gone)])
    func anInterruptionIsSettled(_ saved: Rest.AlarmState, _ isSet: Bool, _ expected: Rest.AlarmState) throws {
        let rest = Rest(id: UUID(), start: now, plannedEnd: now.addingTimeInterval(1200), alert: .alarm, alarm: saved)
        container.mainContext.insert(RestSession(rest))
        try container.mainContext.save()
        alarms.access = .allowed
        if isSet { alarms.set[rest.id] = rest.plannedEnd }
        #expect(relaunched().rests.current?.alarm == expected)
        #expect(alarms.set.keys.contains(rest.id) == (expected == .scheduled))
        #expect(alarms.schedules == 0)
        try expectNoSleep()
    }

    // MARK: Stopping

    @Test func anAlarmThatWontStopStaysOnScreen() async throws {
        let rest = try await start()
        for listFails in [false, true] {
            alarms.removeFails = true
            alarms.listFails = listFails
            #expect(throws: RestError.alarmMayStillSound) { try rests.end(rest.id, now: now) }
            #expect(rests.current?.mayHaveAlarm == true && rests.isUnsure == listFails)
        }
        #expect(throws: RestError.alarmMayStillSound) { try rests.dismiss(rest.id, now: now) }
        await #expect(throws: RestError.alarmMayStillSound) { try await rests.start(.minutes(5), alert: .none, now: { now }) }
        // Nor does it expire while its alarm could still ring.
        clock.now += 86400
        rests.reconcile(now: now)
        #expect(rests.current?.id == rest.id)
        (alarms.removeFails, alarms.listFails) = (false, false)
        try rests.dismiss(rest.id, now: now)
        #expect(rests.current == nil && alarms.set.isEmpty)
    }

    @Test func stoppingItOnTheLockScreenSaysNothingAboutSleep() async throws {
        let rest = try await start()
        clock.now = rest.plannedEnd
        #expect(rests.current?.mayHaveAlarm == true)
        alarms.stopOutsideTheApp(rest.id)
        for _ in 0..<1000 where rests.current?.alarm != .gone { await Task.yield() }
        #expect(rests.current?.alarm == .gone && rests.current?.endedAt == nil)
        try expectNoSleep()
    }

    @Test func anAlarmWithNoRestIsRemoved() {
        alarms.access = .allowed
        alarms.set[UUID()] = now
        #expect(relaunched().rests.current == nil)
        #expect(alarms.set.isEmpty)
        // Someone who never used an alarm causes no calls at all.
        alarms.access = .undecided
        alarms.set[UUID()] = now
        _ = relaunched()
        #expect(alarms.set.count == 1)
    }

    // MARK: Logging sleep afterwards

    @Test func aReportClosesItsOwnRestOnce() async throws {
        let rest = try await start()
        clock.now = rest.plannedEnd.addingTimeInterval(600)
        var draft = NapDraft(after: rest, now: now)
        #expect(draft.minutes == 0 && draft.timing == .unknown && draft.wake == nil)
        draft.minutes = 11
        draft.timing = .now
        // The alarm is still ringing. Saving stops it.
        #expect(try await environment.saveNap(draft, now: now) == .sleep(DateInterval(start: now.addingTimeInterval(-660), end: now)))
        #expect(rests.current == nil && alarms.set.isEmpty)
        #expect(try stored().isEmpty)
        // An old form can't close a newer rest.
        clock.now += 3 * 3600
        let newer = try await start(20, .none)
        clock.now = newer.plannedEnd
        var old = NapDraft(after: rest, now: now)
        old.minutes = 9
        try await environment.saveNap(old, now: now)
        #expect(rests.current == newer)
    }

    @Test func aFailedReportKeepsTheRest() async throws {
        let rest = try await start(25, .none)
        clock.now = rest.plannedEnd
        var draft = NapDraft(after: rest, now: now)
        draft.minutes = 15
        environment.saveContext = { _ in throw MemoryAlarms.Failure() }
        await #expect(throws: MemoryAlarms.Failure.self) { try await environment.saveNap(draft, now: now) }
        #expect(rests.current == rest)
        #expect(try stored() == [rest])
        try expectNoSleep()
    }

    @Test func aReportIsSavedEvenIfTheAlarmWontStop() async throws {
        let rest = try await start()
        clock.now = rest.plannedEnd
        alarms.removeFails = true
        var draft = NapDraft(after: rest, now: now)
        draft.minutes = 15
        try await environment.saveNap(draft, now: now)
        #expect(rests.current?.id == rest.id && rests.current?.mayHaveAlarm == true)
    }

    // MARK: Export and deletion

    @Test func theExportHoldsTheRestWithoutItsAlarm() async throws {
        #expect(try environment.exportFiles(now: now).count == 4)
        let rest = try await start()
        clock.now += 300
        try rests.end(rest.id, now: now)
        let file = try #require(try environment.exportFiles(now: now).last)
        #expect(file.name == "planned-rest.csv" && file.rows == 1)
        #expect(file.table[0] == ["started", "planned_end", "ended_early", "alert", "status"])
        #expect(file.table[1].suffix(2) == ["alarm", "finished"] && !file.text.contains(rest.id.uuidString))
    }

    @Test func deletingEverythingTakesTheAlarmToo() async throws {
        try await start()
        try await environment.eraseAll(now: now)
        #expect(alarms.set.isEmpty && rests.current == nil)
        #expect(try stored().isEmpty)
    }

    @Test func deletingDuringTheStartWaitsAndLeavesNothing() async throws {
        var erase: Task<Void, any Error>?
        alarms.whileScheduling = { [environment, clock] in
            erase = Task { try await environment.eraseAll(now: clock.now) }
            while !environment.isErasing { await Task.yield() }
            for _ in 0..<20 { await Task.yield() }
        }
        _ = try? await start()
        try await erase?.value
        #expect(alarms.schedules == 1 && alarms.set.isEmpty && rests.current == nil)
        #expect(try stored().isEmpty)
        // During the prompt instead: nothing is set at all.
        alarms.access = .undecided
        alarms.whileAsking = { [environment, clock] in
            erase = Task { try await environment.eraseAll(now: clock.now) }
            while !environment.isErasing { await Task.yield() }
        }
        await #expect(throws: RestError.changed) { try await rests.start(.minutes(20), alert: .alarm, now: { now }) }
        try await erase?.value
        #expect(alarms.schedules == 1 && rests.current == nil)
    }

    @Test func anAlarmThatWontStopKeepsItsRowThroughDeletion() async throws {
        let rest = try await start()
        try environment.logEvent(.meal, at: now, now: now)
        alarms.removeFails = true
        await #expect(throws: RestError.alarmOutlivedErase) { try await environment.eraseAll(now: now) }
        #expect(try container.mainContext.fetchCount(FetchDescriptor<JournalRecord>()) == 0)
        #expect(rests.current?.id == rest.id)
        alarms.removeFails = false
        try await environment.eraseAll(now: now)
        #expect(alarms.set.isEmpty && rests.current == nil)
    }
}
