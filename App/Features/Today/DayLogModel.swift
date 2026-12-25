import Foundation
import Observation
import SleepScience
import SwiftData

/// One day's activities, check-ins, naps and, if the user asked for them, workouts. Read from the stores for the date
/// shown, since the dashboard only holds recent days.
@MainActor @Observable
final class DayLogModel {
    struct Row: Identifiable, Equatable {
        enum Kind: Equatable {
            case activity(UUID, DayEventKind, Int?)
            case nap, checkIn, workout
        }
        let id: String
        let kind: Kind
        /// When it happened, or when it ended.
        let time: Date
        let title: String
        let symbol: String
        var detail: String?
    }

    /// A nap with no time. `minutes` is nil for a stored row that can't be read.
    struct Note: Identifiable, Equatable {
        let id: UUID
        let minutes: Int?
        let day: NightKey
    }

    let environment: AppEnvironment
    private let calendar: () -> Calendar
    /// The civil date shown. It stays the same date if the time zone changes.
    private(set) var key: NightKey
    private(set) var notes: [Note] = []
    private(set) var hasLoaded = false
    /// A sleep source failed, so a nap could be missing.
    private(set) var incomplete = false
    var error: String?
    private var activities: [Row] = []
    private var ratings: [Row] = []
    private var naps: [Row] = []
    private var followsToday = true
    private var revision = 0

    init(environment: AppEnvironment, day: Date = .now, now: Date = .now, calendar: @escaping () -> Calendar = { .current }) {
        self.environment = environment
        self.calendar = calendar
        key = NightKey(min(day, now), calendar: calendar())
        followsToday = key == NightKey(now, calendar: calendar())
    }

    var workouts: WorkoutLog { environment.workouts }
    var day: Date { key.date(in: calendar()) ?? .now }

    func isToday(now: Date = .now) -> Bool { key == NightKey(now, calendar: calendar()) }

    /// Newest first. Two things at the same moment always keep the same order.
    var rows: [Row] {
        let day = day
        let exercise = workouts.entries.map { workout in
            Row(id: "workout-" + workout.id.uuidString, kind: .workout, time: workout.end, title: workout.activity, symbol: "figure.run",
                detail: "Health · " + Self.span(workout.start, workout.end, day: day))
        }
        return (activities + ratings + naps + exercise).sorted { ($0.time, $0.id) > ($1.time, $1.id) }
    }

    /// Both ends, so the time beside the row can't be mistaken for the start.
    private static func span(_ start: Date, _ end: Date, day: Date) -> String {
        Formatting.moment(start, relativeTo: day) + " – " + Formatting.time(end)
    }

    func show(_ date: Date, now: Date = .now) {
        let next = NightKey(min(date, now), calendar: calendar())
        followsToday = next == NightKey(now, calendar: calendar())
        guard next != key else { return }
        key = next
        revision += 1
        (activities, ratings, naps, notes) = ([], [], [], [])
        hasLoaded = false
        incomplete = false
        workouts.clear()
    }

    func move(_ days: Int, now: Date = .now) {
        if let date = calendar().date(byAdding: .day, value: days, to: day) { show(date, now: now) }
    }

    /// Someone looking at today just before midnight is still looking at today after it.
    func dayChanged(now: Date = .now) { if followsToday { show(now, now: now) } }

    func load(now: Date = .now) async {
        revision += 1
        let request = revision
        let calendar = calendar()
        let start = day
        let midnight = calendar.startOfDay(offsetBy: 1, from: start)
        do { try readJournal(from: start, to: midnight, calendar: calendar) } catch { self.error = error.localizedDescription }

        // As in the nightly history: reach back a day and past midnight, so joined sleep is whole before it is dated.
        let first = calendar.startOfDay(offsetBy: -1, from: start)
        let last = max(first, min(now, midnight.addingTimeInterval(DisplayConventions.fragmentJoinGap)))
        let allowance = Double(environment.settings().fallAsleepMinutes) * 60
        let read = await environment.combined.readSources(in: DateInterval(start: first, end: last))
        guard request == revision, !Task.isCancelled else { return }
        let history = SleepHistoryView(records: read.records, firstDay: start, lastDay: start, calendar: calendar, fallAsleepAllowance: allowance)
        naps = (history.days.first?.naps ?? []).map { nap in
            Row(id: "nap-\(nap.end.timeIntervalSinceReferenceDate)", kind: .nap, time: nap.end,
                title: "Nap · " + Formatting.duration(nap.asleepDuration), symbol: "powersleep",
                detail: NightSummary.sources([nap]) + " · " + Self.span(nap.start, nap.end, day: start))
        }
        incomplete = read.incomplete
        hasLoaded = true
        await workouts.load(day: start, now: now, calendar: calendar)
    }

    private func readJournal(from start: Date, to end: Date, calendar: Calendar) throws {
        let context = environment.container.mainContext
        let (year, month, dayOfMonth) = (key.year, key.month, key.day)
        let past = Date.distantPast
        let untimed = try context.fetch(FetchDescriptor<JournalRecord>(predicate: #Predicate {
            $0.time == nil && $0.year == year && $0.month == month && $0.day == dayOfMonth
        }))
        let timed = try context.fetch(FetchDescriptor<JournalRecord>(predicate: #Predicate {
            ($0.time ?? past) >= start && ($0.time ?? past) < end
        }))
        let checks = try context.fetch(FetchDescriptor<AlertnessCheck>(predicate: #Predicate {
            $0.recordedAt >= start && $0.recordedAt < end
        }))
        activities = timed.compactMap { record in
            guard case .activity(let kind, let time) = record.content else { return nil }
            return Row(id: "activity-" + record.id.uuidString, kind: .activity(record.id, kind, record.caffeineMG),
                       time: time, title: kind.title, symbol: kind.symbol,
                       detail: record.caffeineMG.map { "\($0) mg" })
        }
        ratings = checks.map { check in
            Row(id: "rating-\(check.recordedAt.timeIntervalSinceReferenceDate)", kind: .checkIn, time: check.recordedAt,
                title: sleepinessLabel(check.rating), symbol: "sun.max", detail: "Check-in · \(check.rating) of 9")
        }
        notes = (untimed + timed).compactMap { record in
            switch record.content {
            case .activity: nil
            case .nap(let minutes): Note(id: record.id, minutes: minutes, day: record.key)
            case nil: Note(id: record.id, minutes: nil, day: record.key)
            }
        }.sorted { ($0.minutes ?? 0, $0.id.uuidString) > ($1.minutes ?? 0, $1.id.uuidString) }
    }
}
