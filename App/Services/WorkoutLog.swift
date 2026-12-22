import Foundation
import HealthKit
import Observation

struct Workout: Identifiable, Equatable {
    let id: UUID
    let start: Date
    let end: Date
    let activity: String
}

@MainActor
protocol WorkoutSource {
    var available: Bool { get }
    func requestRead() async throws
    func read(in day: DateInterval) async throws -> [Workout]
}

struct HealthWorkouts: WorkoutSource {
    private let health = HKHealthStore()
    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    func requestRead() async throws {
        try await health.requestAuthorization(toShare: [], read: [HKObjectType.workoutType()])
    }

    func read(in day: DateInterval) async throws -> [Workout] {
        let predicate = HKQuery.predicateForSamples(withStart: day.start, end: day.end, options: .strictEndDate)
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        return try await query.result(for: health).map { workout in
            let activity = switch workout.workoutActivityType {
            case .walking: "Walk"
            case .running: "Run"
            case .cycling: "Cycling"
            case .swimming: "Swim"
            case .hiking: "Hike"
            case .yoga: "Yoga"
            case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength training"
            default: "Workout"
            }
            return Workout(id: workout.uuid, start: workout.startDate, end: workout.endDate, activity: activity)
        }
    }
}

@MainActor
final class MemoryWorkouts: WorkoutSource {
    var available = true
    var entries: [Workout] = []
    var reads = 0
    var requests = 0
    func requestRead() async throws { requests += 1 }
    func read(in day: DateInterval) async throws -> [Workout] {
        reads += 1
        return entries
    }
}

/// Health can't say whether a read was allowed, so this keeps only the choice to show workouts. Results are held while
/// Day log is open and dropped when it closes, the date changes or the choice is turned off.
@MainActor @Observable
final class WorkoutLog {
    private let key = "showDayWorkouts"
    private let source: any WorkoutSource
    private let defaults: UserDefaults?
    /// The latest read. An answer to an earlier one is dropped.
    private var read = 0
    /// The latest visit. Permission granted after the user left or opted out changes nothing.
    private var visit = 0
    private var shownDay: Date?
    private(set) var enabled: Bool
    private(set) var requesting = false
    private(set) var entries: [Workout] = []
    private(set) var problem: String?
    /// A finished read found no workouts, which may also mean that access is off.
    private(set) var foundNothing = false
    var available: Bool { source.available }

    init(source: any WorkoutSource, defaults: UserDefaults? = nil) {
        self.source = source
        self.defaults = defaults
        enabled = defaults?.bool(forKey: key) == true
    }

    func enable() async {
        guard available, !requesting else { return }
        requesting = true
        defer { requesting = false }
        let request = visit
        do {
            try await source.requestRead()
            guard request == visit else { return }
            enabled = true
            defaults?.set(true, forKey: key)
            problem = nil
        } catch {
            if request == visit { problem = error.localizedDescription }
        }
    }

    func disable() {
        enabled = false
        defaults?.removeObject(forKey: key)
        leave()
    }

    /// The screen closed. Late answers must not fill it in again.
    func leave() {
        visit += 1
        clear()
    }

    func clear() {
        read += 1
        shownDay = nil
        entries = []
        problem = nil
        foundNothing = false
    }

    func load(day: Date, now: Date = .now, calendar: Calendar = .current) async {
        guard enabled, available, !Task.isCancelled, let range = calendar.dateInterval(of: .day, for: day) else { return clear() }
        if shownDay != range.start { clear() }
        shownDay = range.start
        read += 1
        let request = read
        do {
            let results = try await source.read(in: range)
            guard request == read, !Task.isCancelled else { return }
            var seen: Set<UUID> = []
            entries = results.filter {
                $0.end >= range.start && $0.end < range.end && $0.end <= now && $0.start < $0.end && seen.insert($0.id).inserted
            }
            problem = nil
            foundNothing = entries.isEmpty
        } catch {
            guard request == read, !Task.isCancelled else { return }
            entries = []
            foundNothing = false
            problem = error.localizedDescription
        }
    }
}
