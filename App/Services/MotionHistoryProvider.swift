import CoreMotion
import Foundation
import SleepScience

/// The phone's stored motion and step history. iOS keeps about seven days of each (CMMotionActivityManager,
/// CMPedometer). Both are covered by the one Motion & Fitness permission.
@MainActor
protocol MotionHistoryProvider: AnyObject {
    var isAvailable: Bool { get }
    var authorization: MotionAuthorization { get }
    /// Activity records overlapping `from`…`to`, sorted by start. The first may start before `from`. Asking for the
    /// first time shows the Motion & Fitness permission prompt.
    func activity(from: Date, to: Date) async throws -> [MotionRecord]
    /// Step counts over `interval` in slices of `DisplayConventions.stepSliceLength`. Empty if steps are unavailable.
    func steps(in interval: DateInterval) async throws -> [StepSlice]
}

enum MotionAuthorization: Equatable { case notDetermined, authorized, denied, restricted }

extension MotionHistoryProvider {
    /// Automatic detection and diary replay must never initiate a permission prompt.
    var mayRead: Bool { isAvailable && authorization == .authorized }

    /// Core Motion asks on the first query. Only an explicit setup action calls this.
    func requestAccess(now: Date) async throws {
        guard isAvailable, authorization == .notDetermined else { return }
        do {
            _ = try await activity(from: now.addingTimeInterval(-60), to: now)
        } catch {
            if authorization == .denied || authorization == .restricted { return }
            // Apple also returns CMErrorUnknown when this brief probe has no
            // samples. The permission decision still stands. Try the full window.
            let failure = error as NSError
            if authorization == .authorized, failure.domain == CMErrorDomain,
               failure.code == Int(CMErrorUnknown.rawValue) { return }
            throw error
        }
    }
}

@MainActor
final class CoreMotionHistoryProvider: MotionHistoryProvider {
    private let manager = CMMotionActivityManager()
    private let pedometer = CMPedometer()

    var isAvailable: Bool { CMMotionActivityManager.isActivityAvailable() }

    var authorization: MotionAuthorization {
        switch CMMotionActivityManager.authorizationStatus() {
        case .authorized: .authorized
        case .denied: .denied
        case .restricted: .restricted
        default: .notDetermined
        }
    }

    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        guard isAvailable else { return [] }
        let records: [MotionRecord] = try await withCheckedThrowingContinuation { continuation in
            manager.queryActivityStarting(from: from, to: to, to: .main) { activities, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    // Apple can report more than one flag, e.g. stationary in a stopped car.
                    continuation.resume(returning: (activities ?? []).map {
                        let moving = $0.walking || $0.running || $0.cycling || $0.automotive
                        return MotionRecord(start: $0.startDate,
                                            state: Self.state(moving: moving, stationary: $0.stationary, unknown: $0.unknown))
                    })
                }
            }
        }
        return records.sorted { $0.start < $1.start }
    }

    nonisolated static func state(moving: Bool, stationary: Bool, unknown: Bool) -> MotionRecord.State {
        if moving { return .moving }
        if stationary { return .still }
        return unknown ? .unknown : .unclassified
    }

    /// Query groups first to avoid repeated requests for long stretches without steps.
    func steps(in interval: DateInterval) async throws -> [StepSlice] {
        guard CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() != .denied else { return [] }
        return await Self.stepHistory(in: interval) { [pedometer] range in
            await withCheckedContinuation { continuation in
                // This callback runs on CoreMotion's background queue.
                pedometer.queryPedometerData(from: range.start, to: range.end) { @Sendable data, error in
                    guard error == nil, let data, data.numberOfSteps.intValue > 0 || (data.startDate <= range.start && data.endDate >= range.end) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: data.numberOfSteps.intValue)
                }
            }
        }
    }

    /// A complete zero-step hour implies zero in every slice. Query active or incomplete
    /// hours at the original resolution so a brief walk still breaks the right block.
    static func stepHistory(in interval: DateInterval,
                            count: (DateInterval) async -> Int?) async -> [StepSlice] {
        let step = DisplayConventions.stepSliceLength
        var slices: [StepSlice] = []
        var start = interval.start
        while start < interval.end {
            let limit = min(interval.end, start.addingTimeInterval(12 * step))
            let group = DateInterval(start: start, end: limit)
            let quiet = group.duration > step ? await count(group) == 0 : false
            while start < limit {
                let end = min(limit, start.addingTimeInterval(step))
                let slice = DateInterval(start: start, end: end)
                // Omit unavailable slices. A measured zero requires a complete query.
                if let steps = quiet ? 0 : await count(slice) {
                    slices.append(StepSlice(interval: slice, steps: steps))
                }
                start = end
            }
        }
        return slices
    }
}

/// A scripted motion history for previews, tests and the simulator, which has no motion hardware.
@MainActor
final class FakeMotionHistoryProvider: MotionHistoryProvider {
    var isAvailable = true
    var authorization = MotionAuthorization.authorized
    var firstDecision: MotionAuthorization = .authorized
    var history: [MotionRecord]
    var stepHistory: [StepSlice]

    init(history: [MotionRecord] = [], steps: [StepSlice] = []) {
        self.history = history
        stepHistory = steps
    }

    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
        if authorization == .notDetermined { authorization = firstDecision }
        guard mayRead else { return [] }
        let before = history.last { $0.start <= from }
        return (before.map { [$0] } ?? []) + history.filter { $0.start > from && $0.start < to }
    }

    func steps(in interval: DateInterval) async throws -> [StepSlice] {
        stepHistory.filter { $0.interval.intersects(interval) }
    }

    /// An invented week ending at `now`: the phone moves by day and lies still overnight at varying times, with one
    /// night moving throughout (an all-nighter) and one walk in the night that splits the still stretch.
    static func sampleWeek(endingAt now: Date, calendar: Calendar) -> FakeMotionHistoryProvider {
        let today = calendar.startOfDay(for: now)
        var records: [MotionRecord] = []
        var steps: [StepSlice] = []
        let onsets = [(23, 30), (0, 15), (23, 0), (1, 0), (22, 45), (23, 50), (0, 30), (23, 15)]
        for offset in (0...7).reversed() {
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            let eveningBefore = calendar.date(byAdding: .day, value: -1, to: day)!
            let onset = onsets[offset]
            let onsetDay = onset.0 >= 12 ? eveningBefore : day
            let sleepStart = calendar.date(bySettingHour: onset.0, minute: onset.1, second: 0, of: onsetDay)!
            let morning = calendar.date(bySettingHour: 6, minute: 50 + offset, second: 0, of: day)!
            records.append(MotionRecord(start: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: eveningBefore)!,
                                        isStill: false))
            if offset == 3 { continue }  // moving all night
            records.append(MotionRecord(start: sleepStart, isStill: true))
            records.append(MotionRecord(start: morning, isStill: false))
            if offset == 5 {
                let walk = calendar.date(bySettingHour: 3, minute: 0, second: 0, of: day)!
                steps += (0..<6).map {
                    StepSlice(interval: DateInterval(start: walk.addingTimeInterval(Double($0) * 300), duration: 300),
                              steps: 30)
                }
            }
        }
        return FakeMotionHistoryProvider(history: records.filter { $0.start <= now }.sorted { $0.start < $1.start },
                                         steps: steps.filter { $0.interval.end <= now })
    }
}

/// Resolves every undecided night in the available motion history in one pass (SCIENCE.md 3.1, "Back-fill"). There
/// is never a queue of nights waiting for the user: each night ends up detected, marked "no sleep", or left to gap
/// filling.
@MainActor
struct NightDetectionService {
    let provider: any MotionHistoryProvider
    let manualStore: ManualSleepStore
    let combined: CombinedSleepStore

    /// Days of motion history iOS keeps.
    static let historyDays = 7
    private static let scheduleHistoryDays = 28

    struct Outcome: Equatable {
        /// A motion read completed with permission still granted.
        var completed = false
        /// No decided night is still waiting for the current rule because the phone returned nothing.
        var appliedRule = false
    }

    /// `redecide` replaces final detections too, for nights whose whole search window is still in the phone's history.
    /// `openSince` is when the app came to the front, if it is there now. In the morning that shows last night at once.
    @discardableResult
    func run(now: Date, calendar: Calendar, redecide: Bool = false, openSince: Date? = nil) async throws -> Outcome {
        guard provider.mayRead else { return Outcome() }
        let range = try await combined.records(days: Self.scheduleHistoryDays, endingAt: now, calendar: calendar)
        // Health's time in bed ranks below motion. Left in, it could join a short entry and make it look like a night.
        let higher = range.records.withoutDetections.samples.filter { $0.origin != .healthKit || $0.kind != .inBed }
        let ranked = DayAssigner.days(from: EpisodeMerger.episodes(from: higher),
                                      noSleepDays: range.records.noSleepDays, firstDay: range.firstDay,
                                      lastDay: range.lastDay, calendar: calendar)
        let byDay = Dictionary(ranked.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })

        let today = calendar.startOfDay(for: now)
        let historyStart = now.addingTimeInterval(-Double(Self.historyDays) * 86400)
        var nights: [Date] = []
        var decided: Set<Date> = []
        for offset in 0..<Self.historyDays {
            let night = calendar.startOfDay(offsetBy: -offset, from: today)
            let day = byDay[night] ?? SleepDay(day: night)
            if try manualStore.isDetectionSuppressed(nightEndingOn: night) || !NightDetector.needsDetection(day) {
                // A higher-ranked source or a correction now covers this night.
                try manualStore.clearDetection(nightEndingOn: night)
                continue
            }
            // A change of time zone can move a short entry to this date.
            try manualStore.clearReplacedDetection(nightEndingOn: night)
            if try !manualStore.hasFinalDetection(nightEndingOn: night) {
                nights.append(night)
            } else if redecide, let window = NightDetector.window(forNightEndingOn: night, calendar: calendar),
                      window.start >= historyStart {
                nights.append(night)
                decided.insert(night)
            }
        }
        try manualStore.context.save()
        if !nights.contains(today) { manualStore.nightSoFar = nil }
        guard let earliest = nights.last,
              let firstWindow = NightDetector.window(forNightEndingOn: earliest, calendar: calendar),
              provider.mayRead, let activity = try? await provider.activity(from: firstWindow.start, to: now),
              provider.mayRead else { return Outcome() }
        // Nothing at all can't change what earlier reads found.
        guard !activity.isEmpty else { return Outcome(completed: true, appliedRule: decided.isEmpty) }
        // Closed nights do not use the provisional deadline. Resolve them first
        // so today's deadline includes the same history on first launch and refresh.
        for night in nights.reversed() {
            guard let window = NightDetector.window(forNightEndingOn: night, calendar: calendar),
                  now > window.start else { continue }
            let final = NightDetector.isFinal(nightEndingOn: night, now: now, calendar: calendar)
            var wake = DisplayConventions.defaultHabitualWake
            var usualBedtime: ClockTime?
            var usual = HabitualSchedule.default
            if try !final || manualStore.appUses().contains(where: window.contains) {
                let history = try await combined.history(days: Self.scheduleHistoryDays, endingAt: now, calendar: calendar)
                let prior = history.days.filter { $0.day < night }
                let schedule = HabitualSchedule.from(days: prior, through: night, calendar: calendar)
                usual = schedule
                wake = schedule.wake
                usualBedtime = schedule.isDefault ? nil : schedule.onset
            }
            guard provider.mayRead else { return Outcome() }
            let interval = DateInterval(start: window.start, end: min(window.end, now))
            let steps = try await provider.steps(in: interval)
            guard provider.mayRead else { return Outcome() }
            var detection = NightDetector.detect(nightEndingOn: night, activity: activity, steps: steps,
                                                 habitualWake: wake, now: now, calendar: calendar)
            var isSoFar = false
            if detection == .undecided, !final, let openSince,
               let found = NightDetector.nightSoFar(nightEndingOn: night, activity: activity, steps: steps, opened: min(openSince, now),
                                                    schedule: usual, calendar: calendar) {
                detection = .night(found)
                isSoFar = true
            }
            // Reading history takes a while; the user may have corrected this night in the meantime.
            guard try !manualStore.hasHandRecord(nightEndingOn: night) else { continue }
            // A decided night is replaced only by another decision, never by a gap.
            if detection == .undecided, decided.contains(night) { continue }
            try manualStore.store(detection, nightEndingOn: night, final: final, usualBedtime: usualBedtime, now: now)
            if night == today { manualStore.nightSoFar = isSoFar ? night : nil }
        }
        return Outcome(completed: true, appliedRule: true)
    }
}
