import Foundation
import SwiftData
import SleepScience

/// Sleep the app records itself, in SwiftData: typed entries, Shortcuts/in-app logging, motion-detected nights and
/// "no sleep" marks (said by the user or detected).
@MainActor
final class ManualSleepStore: SleepStore {
    enum BedtimeResult: Equatable { case started, replacedOpenBedtime }
    enum WakeResult: Equatable { case logged, discardedTooLong, ignoredNoOpenBedtime }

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
                // Typed entries count as sleep; phone-only origins as time in bed (SCIENCE.md rules 5, 5a, 3.1).
                return SleepSample(interval: span, kind: entry.origin == .typed ? .asleep : .inBed,
                                   source: Bundle.main.bundleIdentifier ?? "Sleep", origin: entry.origin)
            }
        let cal = calendar()
        var records = SleepRecords(samples: samples)
        for mark in try marks() {
            guard let day = mark.day(in: cal), let end = cal.date(byAdding: .day, value: 1, to: day),
                  day < interval.end, end > interval.start else { continue }
            if mark.isDetected {
                records.detectedNoSleepDays.insert(day)
            } else {
                records.noSleepDays.insert(day)
            }
        }
        return records
    }

    /// All entries, newest first.
    func entries() throws -> [SleepEntry] {
        try context.fetch(FetchDescriptor<SleepEntry>(sortBy: [SortDescriptor(\.start, order: .reverse)]))
    }

    func openEntry() throws -> SleepEntry? {
        try entries().first { $0.status == .open }
    }

    private func marks() throws -> [NoSleepMark] {
        try context.fetch(FetchDescriptor<NoSleepMark>())
    }

    /// Nights the user marked "I didn't sleep", newest first.
    func noSleepDays() throws -> [Date] {
        let cal = calendar()
        return try marks().filter { !$0.isDetected }.compactMap { $0.day(in: cal) }.sorted(by: >)
    }

    /// Nights detection marked "no sleep", newest first.
    func detectedNoSleepDays() throws -> [Date] {
        let cal = calendar()
        return try marks().filter(\.isDetected).compactMap { $0.day(in: cal) }.sorted(by: >)
    }

    private func night(of entry: SleepEntry) -> Date? {
        entry.end.map { calendar().startOfDay(for: $0) }
    }

    // MARK: Typed entries

    @discardableResult
    func add(start: Date, end: Date, now: Date = .now) throws -> SleepEntry {
        let entry = SleepEntry(start: start, end: max(start, end), origin: .typed, status: .complete, now: now)
        context.insert(entry)
        try clearNoSleepMarks(ifMainSleep: entry)
        try context.save()
        return entry
    }

    /// Any edit makes the entry the user's stated truth, which detection never overwrites (SCIENCE.md 3.1).
    func update(_ entry: SleepEntry, start: Date, end: Date, now: Date = .now) throws {
        entry.start = start
        entry.end = max(start, end)
        entry.origin = .typed
        entry.status = .complete
        entry.updatedAt = now
        try clearNoSleepMarks(ifMainSleep: entry)
        try context.save()
    }

    /// Deleting a detected night is a correction: detection never fills that night again.
    func delete(_ entry: SleepEntry) throws {
        if entry.origin == .motionDetected, let night = night(of: entry) {
            try suppressDetection(nightEndingOn: night)
        }
        context.delete(entry)
        try context.save()
    }

    // MARK: "No sleep"

    func markNoSleep(nightEndingOn day: Date) throws {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        for mark in try marks() where mark.day(in: cal) == start {
            if !mark.isDetected { return }
            context.delete(mark)
        }
        context.insert(NoSleepMark(day: start, calendar: cal))
        try context.save()
    }

    /// Removing a detected mark is a correction: detection never marks that night again.
    func unmarkNoSleep(nightEndingOn day: Date) throws {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        for mark in try marks() where mark.day(in: cal) == start {
            if mark.isDetected { try suppressDetection(nightEndingOn: start) }
            context.delete(mark)
        }
        try context.save()
    }

    /// The most recent statement wins: recording main sleep for a night removes any "no sleep" mark on it.
    private func clearNoSleepMarks(ifMainSleep entry: SleepEntry) throws {
        guard let span = entry.interval else { return }
        let cal = calendar()
        let episode = SleepEpisode(fragments: [span], quality: .manual, origins: [entry.origin])
        guard !DayAssigner.isNap(episode, in: cal) else { return }
        let day = DayAssigner.day(of: episode, in: cal)
        for mark in try marks() where mark.day(in: cal) == day {
            context.delete(mark)
        }
    }

    // MARK: Bedtime and wake-up (Shortcuts actions and the in-app control share this)

    /// A second bedtime replaces an open one, since the first was a misfire or a false start.
    @discardableResult
    func logBedtime(at time: Date) throws -> BedtimeResult {
        try discardStaleOpenEntries(now: time)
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

    /// A wake-up with no open bedtime is ignored; one after an implausibly long open episode discards it, leaving
    /// the night to motion detection (SCIENCE.md 3.1).
    @discardableResult
    func logWakeUp(at time: Date) throws -> WakeResult {
        guard let open = try openEntry(), time > open.start else { return .ignoredNoOpenBedtime }
        if time.timeIntervalSince(open.start) > DisplayConventions.openEpisodeDiscardThreshold {
            context.delete(open)
            try context.save()
            return .discardedTooLong
        }
        open.end = time
        open.status = .complete
        open.updatedAt = time
        try clearDetection(nightEndingOn: calendar().startOfDay(for: time))
        try clearNoSleepMarks(ifMainSleep: open)
        try context.save()
        return .logged
    }

    func discardStaleOpenEntries(now: Date) throws {
        var changed = false
        for entry in try entries() where entry.status == .open
            && now.timeIntervalSince(entry.start) > DisplayConventions.openEpisodeDiscardThreshold {
            context.delete(entry)
            changed = true
        }
        if changed { try context.save() }
    }

    // MARK: Motion detection results

    func isDetectionSuppressed(nightEndingOn day: Date) throws -> Bool {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        return try context.fetch(FetchDescriptor<DetectionSuppression>()).contains { $0.day(in: cal) == start }
    }

    private func suppressDetection(nightEndingOn day: Date) throws {
        guard try !isDetectionSuppressed(nightEndingOn: day) else { return }
        context.insert(DetectionSuppression(day: day, calendar: calendar()))
    }

    /// Whether a final detection is already stored for the night, so re-detection leaves it alone. This also keeps
    /// a decided night from being lost when its motion history ages out after seven days.
    func hasFinalDetection(nightEndingOn day: Date) throws -> Bool {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        if try marks().contains(where: { $0.isDetected && $0.detectionFinal && $0.day(in: cal) == start }) { return true }
        return try entries().contains { $0.origin == .motionDetected && $0.detectionFinal && night(of: $0) == start }
    }

    /// Removes any detection stored for the night (a detected entry or detected mark). Hand entries are untouched.
    func clearDetection(nightEndingOn day: Date) throws {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        for mark in try marks() where mark.isDetected && mark.day(in: cal) == start {
            context.delete(mark)
        }
        for entry in try entries() where entry.origin == .motionDetected && night(of: entry) == start {
            context.delete(entry)
        }
    }

    /// Replaces whatever detection had stored for the night with `detection`.
    func store(_ detection: NightDetection, nightEndingOn day: Date, final: Bool, now: Date) throws {
        let cal = calendar()
        try clearDetection(nightEndingOn: day)
        switch detection {
        case .night(let interval):
            context.insert(SleepEntry(start: interval.start, end: interval.end, origin: .motionDetected,
                                      status: .complete, now: now, detectionFinal: final))
        case .noSleep(let provisional):
            context.insert(NoSleepMark(day: cal.startOfDay(for: day), calendar: cal, isDetected: true,
                                       detectionFinal: final && !provisional))
        case .undecided:
            break
        }
        try context.save()
    }
}
