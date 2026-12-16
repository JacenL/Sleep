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
    /// Detection may run: available and not refused. Not-determined runs too, since the query shows the prompt.
    var mayRead: Bool { isAvailable && authorization != .denied && authorization != .restricted }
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
                    // The agreed convention: stationary, or no estimate (phone off), counts as still (SCIENCE.md 3.1).
                    continuation.resume(returning: (activities ?? []).map {
                        MotionRecord(start: $0.startDate, isStill: $0.stationary || $0.unknown)
                    })
                }
            }
        }
        return records.sorted { $0.start < $1.start }
    }

    /// CMPedometer returns one total per query, so each slice is its own query.
    func steps(in interval: DateInterval) async throws -> [StepSlice] {
        guard CMPedometer.isStepCountingAvailable(), CMPedometer.authorizationStatus() != .denied else { return [] }
        var slices: [StepSlice] = []
        var start = interval.start
        while start < interval.end {
            let end = min(start.addingTimeInterval(DisplayConventions.stepSliceLength), interval.end)
            let steps: Int = await withCheckedContinuation { continuation in
                // CoreMotion calls back on its own queue. Without @Sendable the closure would inherit the main actor
                // and trap at run time, on a real device only.
                pedometer.queryPedometerData(from: start, to: end) { @Sendable data, _ in
                    continuation.resume(returning: data?.numberOfSteps.intValue ?? 0)
                }
            }
            slices.append(StepSlice(interval: DateInterval(start: start, end: end), steps: steps))
            start = end
        }
        return slices
    }
}

/// A scripted motion history for previews, tests and the simulator, which has no motion hardware.
@MainActor
final class FakeMotionHistoryProvider: MotionHistoryProvider {
    var isAvailable = true
    var authorization = MotionAuthorization.authorized
    var history: [MotionRecord]
    var stepHistory: [StepSlice]

    init(history: [MotionRecord] = [], steps: [StepSlice] = []) {
        self.history = history
        stepHistory = steps
    }

    func activity(from: Date, to: Date) async throws -> [MotionRecord] {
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

    func run(now: Date, calendar: Calendar) async throws {
        guard provider.mayRead else { return }
        let range = try await combined.records(days: 28, endingAt: now, calendar: calendar)
        let ranked = DayAssigner.days(from: EpisodeMerger.episodes(from: range.records.withoutDetections.samples),
                                      noSleepDays: range.records.noSleepDays, firstDay: range.firstDay,
                                      lastDay: range.lastDay, calendar: calendar)
        let all = SleepHistoryView(records: range.records, firstDay: range.firstDay, lastDay: range.lastDay,
                                   calendar: calendar)
        let schedule = HabitualSchedule.from(days: all.days, through: range.lastDay, calendar: calendar)
        let byDay = Dictionary(ranked.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })

        let today = calendar.startOfDay(for: now)
        var nights: [Date] = []
        for offset in 0..<Self.historyDays {
            guard let night = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let day = byDay[night] ?? SleepDay(day: night)
            if try manualStore.isDetectionSuppressed(nightEndingOn: night) || !NightDetector.needsDetection(day) {
                // A higher-ranked source or a correction now covers this night.
                try manualStore.clearDetection(nightEndingOn: night)
            } else if try !manualStore.hasFinalDetection(nightEndingOn: night) {
                nights.append(night)
            }
        }
        guard let earliest = nights.last,
              let firstWindow = NightDetector.window(forNightEndingOn: earliest, calendar: calendar) else {
            try manualStore.context.save()
            return
        }

        // Unreadable history (for example, the user just refused the prompt) leaves nights missing (SCIENCE.md 3.1).
        guard let activity = try? await provider.activity(from: firstWindow.start, to: now) else {
            try manualStore.context.save()
            return
        }
        for night in nights {
            guard let window = NightDetector.window(forNightEndingOn: night, calendar: calendar),
                  now > window.start else { continue }
            let steps = try await provider.steps(in: DateInterval(start: window.start, end: min(window.end, now)))
            let detection = NightDetector.detect(nightEndingOn: night, activity: activity, steps: steps,
                                                 habitualWake: schedule.wake, now: now, calendar: calendar)
            // Reading history takes a while; the user may have corrected this night in the meantime.
            guard try !manualStore.hasHandRecord(nightEndingOn: night) else { continue }
            try manualStore.store(detection, nightEndingOn: night,
                                  final: NightDetector.isFinal(nightEndingOn: night, now: now, calendar: calendar),
                                  now: now)
        }
    }
}
