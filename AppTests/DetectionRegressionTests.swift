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
