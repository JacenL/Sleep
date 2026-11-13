import Foundation
import SwiftData
import SleepScience

/// Sleep the app records itself, in SwiftData: typed entries, Shortcuts/button logging, confirmed motion
/// suggestions and "I didn't sleep" marks.
@MainActor
final class ManualSleepStore: SleepStore {
    enum BedtimeResult: Equatable { case started, replacedOpenBedtime }
    enum WakeResult: Equatable { case logged, needsReview, ignoredNoOpenBedtime }

    /// Held so the context's container outlives every use of the context.
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    private let calendar: () -> Calendar

    init(container: ModelContainer, calendar: @escaping () -> Calendar = { .current }) {
        self.container = container
        self.calendar = calendar
    }

    // MARK: Reading

    func records(in interval: DateInterval) async throws -> SleepRecords {
        try currentRecords(in: interval)
    }

    func currentRecords(in interval: DateInterval) throws -> SleepRecords {
        let samples = try entries()
            .filter { $0.status == .complete }
            .compactMap { entry -> SleepSample? in
                guard let span = entry.interval, span.intersects(interval) else { return nil }
                // Typed entries count as sleep; phone-only origins as time in bed (SCIENCE.md rules 5, 5a).
                return SleepSample(interval: span, kind: entry.origin == .typed ? .asleep : .inBed,
                                   source: Bundle.main.bundleIdentifier ?? "Sleep", origin: entry.origin)
            }
        let cal = calendar()
        let days = try context.fetch(FetchDescriptor<NoSleepMark>())
            .compactMap { $0.day(in: cal) }
            .filter { day in
                let end = cal.date(byAdding: .day, value: 1, to: day)!
                return day < interval.end && end > interval.start
            }
        return SleepRecords(samples: samples, noSleepDays: Set(days))
    }

    /// All entries, newest first.
    func entries() throws -> [SleepEntry] {
        try context.fetch(FetchDescriptor<SleepEntry>(sortBy: [SortDescriptor(\.start, order: .reverse)]))
    }

    func openEntry() throws -> SleepEntry? {
        try entries().first { $0.status == .open }
    }

    func noSleepDays() throws -> [Date] {
        let cal = calendar()
        return try context.fetch(FetchDescriptor<NoSleepMark>()).compactMap { $0.day(in: cal) }.sorted(by: >)
    }

    // MARK: Typed entries

    @discardableResult
    func add(start: Date, end: Date, now: Date = .now) throws -> SleepEntry {
        let entry = SleepEntry(start: start, end: max(start, end), origin: .typed, status: .complete, now: now)
        context.insert(entry)
        try clearNoSleepMark(ifMainSleep: entry)
        try context.save()
        return entry
    }

    /// Any edit makes the entry the user's stated truth (SCIENCE.md rule 5a, last sentence).
    func update(_ entry: SleepEntry, start: Date, end: Date, now: Date = .now) throws {
        entry.start = start
        entry.end = max(start, end)
        entry.origin = .typed
        entry.status = .complete
        entry.updatedAt = now
        try clearNoSleepMark(ifMainSleep: entry)
        try context.save()
    }

    func delete(_ entry: SleepEntry) throws {
        context.delete(entry)
        try context.save()
    }

    // MARK: "I didn't sleep"

    func markNoSleep(nightEndingOn day: Date) throws {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        guard try !noSleepDays().contains(start) else { return }
        context.insert(NoSleepMark(day: start, calendar: cal))
        try context.save()
    }

    func unmarkNoSleep(nightEndingOn day: Date) throws {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        for mark in try context.fetch(FetchDescriptor<NoSleepMark>()) where mark.day(in: cal) == start {
            context.delete(mark)
        }
        try context.save()
    }

    /// The most recent statement wins: recording main sleep for a night removes an earlier "I didn't sleep".
    private func clearNoSleepMark(ifMainSleep entry: SleepEntry) throws {
        guard let span = entry.interval else { return }
        let cal = calendar()
        let episode = SleepEpisode(fragments: [span], quality: .manual, origins: [entry.origin])
        guard !DayAssigner.isNap(episode, in: cal) else { return }
        let day = DayAssigner.day(of: episode, in: cal)
        for mark in try context.fetch(FetchDescriptor<NoSleepMark>()) where mark.day(in: cal) == day {
            context.delete(mark)
        }
    }

    // MARK: Bedtime and wake-up (Shortcuts actions and the in-app button share this)

    /// A second bedtime replaces an open one, since the first was a misfire or a false start.
    @discardableResult
    func logBedtime(at time: Date) throws -> BedtimeResult {
        try reviewStaleOpenEntries(now: time)
        if let open = try openEntry() {
            open.start = time
            open.updatedAt = time
            try context.save()
            return .replacedOpenBedtime
        }
        context.insert(SleepEntry(start: time, end: nil, origin: .automation, status: .open, now: time))
        try context.save()
        return .started
    }

    /// A wake-up with no open bedtime is ignored; one after an implausibly long open episode is set aside
    /// for review instead of being counted.
    @discardableResult
    func logWakeUp(at time: Date) throws -> WakeResult {
        guard let open = try openEntry(), time > open.start else { return .ignoredNoOpenBedtime }
        open.end = time
        open.updatedAt = time
        let tooLong = time.timeIntervalSince(open.start) > DisplayConventions.openEpisodeReviewThreshold
        open.status = tooLong ? .needsReview : .complete
        if !tooLong { try clearNoSleepMark(ifMainSleep: open) }
        try context.save()
        return tooLong ? .needsReview : .logged
    }

    /// Closes open bedtimes older than the review threshold, so a missed wake-up never becomes a huge night.
    func reviewStaleOpenEntries(now: Date) throws {
        var changed = false
        for entry in try entries() where entry.status == .open
            && now.timeIntervalSince(entry.start) > DisplayConventions.openEpisodeReviewThreshold {
            entry.status = .needsReview
            entry.updatedAt = now
            changed = true
        }
        if changed { try context.save() }
    }

    func entriesNeedingReview() throws -> [SleepEntry] {
        try entries().filter { $0.status == .needsReview }
    }

    // MARK: Motion suggestions

    func pendingSuggestions() throws -> [MotionSuggestion] {
        try context.fetch(FetchDescriptor<MotionSuggestion>(sortBy: [SortDescriptor(\.start, order: .reverse)]))
            .filter { $0.status == .pending }
    }

    /// "Yes": the stretch becomes a time-in-bed entry, still marked as coming from phone motion.
    func confirm(_ suggestion: MotionSuggestion, now: Date = .now) throws {
        let entry = SleepEntry(start: suggestion.start, end: suggestion.end, origin: .motionConfirmed,
                               status: .complete, now: now)
        context.insert(entry)
        suggestion.status = .confirmed
        try clearNoSleepMark(ifMainSleep: entry)
        try context.save()
    }

    /// "Adjust": the edited times are the user's own statement.
    func adjust(_ suggestion: MotionSuggestion, start: Date, end: Date, now: Date = .now) throws {
        suggestion.status = .confirmed
        try add(start: start, end: end, now: now)
    }

    /// "I didn't sleep" on a suggestion card.
    func rejectAsNoSleep(_ suggestion: MotionSuggestion) throws {
        suggestion.status = .dismissed
        try markNoSleep(nightEndingOn: suggestion.end)
    }

    /// Records a suggestion for the night it ends on. A pending one for the same night is updated (the night
    /// may still have been in progress last time); a confirmed or dismissed one is never offered again.
    func storeSuggestion(_ interval: DateInterval) throws {
        let cal = calendar()
        let night = cal.startOfDay(for: interval.end)
        let sameNight = try context.fetch(FetchDescriptor<MotionSuggestion>())
            .filter { cal.startOfDay(for: $0.end) == night }
        if let pending = sameNight.first(where: { $0.status == .pending }) {
            pending.start = interval.start
            pending.end = interval.end
        } else if sameNight.isEmpty {
            context.insert(MotionSuggestion(interval: interval))
        } else {
            return
        }
        try context.save()
    }

    /// Withdraws pending suggestions for nights that now have night data from any source.
    func withdrawSuggestions(forNightsWithData days: Set<Date>) throws {
        let cal = calendar()
        var changed = false
        for suggestion in try pendingSuggestions() where days.contains(cal.startOfDay(for: suggestion.end)) {
            suggestion.status = .dismissed
            changed = true
        }
        if changed { try context.save() }
    }
}
