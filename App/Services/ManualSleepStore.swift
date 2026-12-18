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
            guard let day = mark.day(in: cal), day < interval.end,
                  cal.startOfDay(offsetBy: 1, from: day) > interval.start else { continue }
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

    /// The night a detected entry was found for. Its stretch can end before midnight, in the evening part of the next
    /// day's search window, so the end's calendar day alone is not enough.
    private func night(ofDetected entry: SleepEntry) -> Date? {
        guard let end = entry.end else { return nil }
        let cal = calendar()
        let endDay = cal.startOfDay(for: end)
        let next = cal.startOfDay(offsetBy: 1, from: endDay)
        if let window = NightDetector.window(forNightEndingOn: next, calendar: cal), end > window.start {
            return next
        }
        return endDay
    }

    // MARK: Typed entries

    @discardableResult
    func add(start: Date, end: Date, now: Date = .now) throws -> SleepEntry {
        let entry = SleepEntry(start: start, end: max(start, end), origin: .typed, status: .complete, now: now)
        context.insert(entry)
        try reconcileMainSleep(entry)
        try context.save()
        return entry
    }

    /// Any edit makes the entry the user's stated truth, which detection never overwrites (SCIENCE.md 3.1).
    func update(_ entry: SleepEntry, start: Date, end: Date, now: Date = .now) throws {
        // Re-detection may have removed the entry while the editor was open; the user's times still count.
        guard entry.modelContext != nil, !entry.isDeleted else {
            try add(start: start, end: end, now: now)
            return
        }
        // Remember the original search window even if the correction moves
        // the entry to a different date or turns it into a nap.
        if entry.origin == .motionDetected, let night = night(ofDetected: entry) {
            try suppressDetection(nightEndingOn: night)
        }
        entry.start = start
        entry.end = max(start, end)
        entry.origin = .typed
        entry.status = .complete
        entry.updatedAt = now
        try reconcileMainSleep(entry)
        try context.save()
    }

    /// Deleting a detected night is a correction: detection never fills that night again.
    func delete(_ entry: SleepEntry) throws {
        if entry.origin == .motionDetected, let night = night(ofDetected: entry) {
            try suppressDetection(nightEndingOn: night)
        }
        context.delete(entry)
        try context.save()
    }

    /// What this app stored for a calendar day: entries ending on it, and whether the user said they didn't sleep.
    func stored(onDay day: Date) throws -> (entries: [SleepEntry], markedNoSleep: Bool) {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        let listed = try entries().filter { entry in
            entry.status == .complete && entry.end.map { cal.startOfDay(for: $0) == start } == true
        }
        return (listed, try marks().contains { !$0.isDetected && $0.day(in: cal) == start })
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

    /// Resolve lower-ranked records at save time, even if motion access is now
    /// off or the night is older than the available sensor history.
    private func reconcileMainSleep(_ entry: SleepEntry) throws {
        guard let span = entry.interval else { return }
        let cal = calendar()
        let episode = SleepEpisode(fragments: [span], quality: .manual, origins: [entry.origin])
        guard !DayAssigner.isNap(episode, in: cal) else { return }
        let day = DayAssigner.day(of: episode, in: cal)
        try clearDetection(nightEndingOn: day)
        // Only another hand entry can override an explicit all-nighter.
        guard entry.origin == .typed else { return }
        for mark in try marks() where !mark.isDetected && mark.day(in: cal) == day {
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
        try reconcileMainSleep(open)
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

    // MARK: App use

    /// Longer than the phone keeps motion, so a night decided again finds the same uses.
    private static let appUseKept: TimeInterval = 9 * 86400

    func logAppUse(at time: Date) throws {
        context.insert(AppUse(at: time))
        let oldest = time.addingTimeInterval(-Self.appUseKept)
        for use in try context.fetch(FetchDescriptor<AppUse>()) where use.at < oldest { context.delete(use) }
        try context.save()
    }

    func appUses() throws -> [Date] {
        try context.fetch(FetchDescriptor<AppUse>(sortBy: [SortDescriptor(\.at)])).map(\.at)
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
        return try entries().contains { $0.origin == .motionDetected && $0.detectionFinal && night(ofDetected: $0) == start }
    }

    /// Whether the user or an automation has settled the night: main sleep, a "no sleep" mark, or a removed detection.
    func hasHandRecord(nightEndingOn day: Date) throws -> Bool {
        if try isDetectionSuppressed(nightEndingOn: day) { return true }
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        if try marks().contains(where: { !$0.isDetected && $0.day(in: cal) == start }) { return true }
        return try entries().contains { entry in
            guard entry.status == .complete, entry.origin != .motionDetected, let span = entry.interval else { return false }
            let episode = SleepEpisode(fragments: [span], quality: .manual, origins: [entry.origin])
            return !DayAssigner.isNap(episode, in: cal) && DayAssigner.day(of: episode, in: cal) == start
        }
    }

    private func detectedEntries(nightEndingOn start: Date) throws -> [SleepEntry] {
        try entries().filter { $0.origin == .motionDetected && night(ofDetected: $0) == start }
    }

    /// Removes any detection stored for the night (a detected entry or detected mark). Hand entries are untouched.
    func clearDetection(nightEndingOn day: Date) throws {
        let cal = calendar()
        let start = cal.startOfDay(for: day)
        for mark in try marks() where mark.isDetected && mark.day(in: cal) == start {
            context.delete(mark)
        }
        for entry in try detectedEntries(nightEndingOn: start) {
            context.delete(entry)
        }
    }

    /// Replaces whatever detection had stored for the night with `detection`. A night already stored is updated in
    /// place, so an editor open on it keeps a live entry.
    func store(_ detection: NightDetection, nightEndingOn day: Date, final: Bool, usualBedtime: ClockTime? = nil, now: Date) throws {
        let cal = calendar()
        let existing = try detectedEntries(nightEndingOn: cal.startOfDay(for: day)).first
        var detection = detection
        var bedtime: Date?
        if case .night(let found) = detection {
            // A bedtime with no wake-up is enough. It sets the earliest start and motion supplies the rest.
            let open = try openEntry()
            for tap in [open?.start, existing?.loggedBedtime].compactMap({ $0 }) {
                guard let night = NightDetector.night(found, notBefore: tap, nightEndingOn: day, calendar: cal) else { continue }
                detection = .night(night)
                bedtime = tap
                if let open, tap == open.start { context.delete(open) }
                break
            }
        }
        if case .night(let found) = detection {
            detection = .night(NightDetector.night(found, afterAppUse: try appUses(), usualBedtime: usualBedtime, nightEndingOn: day, calendar: cal))
        }
        if case .night(let interval) = detection, let existing {
            existing.start = interval.start
            existing.end = interval.end
            existing.loggedBedtime = bedtime
            existing.detectionFinal = final
            existing.updatedAt = now
            try context.save()
            return
        }
        try clearDetection(nightEndingOn: day)
        switch detection {
        case .night(let interval):
            let entry = SleepEntry(start: interval.start, end: interval.end, origin: .motionDetected,
                                   status: .complete, now: now, detectionFinal: final)
            entry.loggedBedtime = bedtime
            context.insert(entry)
        case .noSleep(let provisional):
            context.insert(NoSleepMark(day: cal.startOfDay(for: day), calendar: cal, isDetected: true,
                                       detectionFinal: final && !provisional))
        case .undecided:
            break
        }
        try context.save()
    }
}
