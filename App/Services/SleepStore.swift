import Foundation
import SleepScience

/// Raw sleep records from one or more sources, before merging. Merging and day assignment happen in the
/// science package (`EpisodeMerger`, `DayAssigner`).
struct SleepRecords: Sendable, Equatable {
    var samples: [SleepSample] = []
    /// Start of each local calendar day whose night the user marked "I didn't sleep".
    var noSleepDays: Set<Date> = []
    /// Start of each local calendar day whose night motion detection found not slept.
    var detectedNoSleepDays: Set<Date> = []

    static func + (lhs: SleepRecords, rhs: SleepRecords) -> SleepRecords {
        SleepRecords(samples: lhs.samples + rhs.samples, noSleepDays: lhs.noSleepDays.union(rhs.noSleepDays),
                     detectedNoSleepDays: lhs.detectedNoSleepDays.union(rhs.detectedNoSleepDays))
    }

    /// Everything except motion detection's own results: the input detection checks for higher-ranked data.
    var withoutDetections: SleepRecords {
        SleepRecords(samples: samples.filter { $0.origin != .motionDetected }, noSleepDays: noSleepDays)
    }
}

/// A source of sleep records. Real implementations: `HealthKitSleepStore`, `ManualSleepStore`; combined by
/// `CombinedSleepStore`; faked by `FixtureSleepStore` for previews and tests.
@MainActor
protocol SleepStore: AnyObject {
    /// Records overlapping `interval`.
    func records(in interval: DateInterval) async throws -> SleepRecords
}

/// Merges every source into episodes and days, following SCIENCE.md section 3.
@MainActor
final class CombinedSleepStore: SleepStore {
    private let stores: [any SleepStore]

    init(_ stores: [any SleepStore]) {
        self.stores = stores
    }

    /// A store that fails (for example HealthKit unavailable) is left out rather than hiding the others.
    func records(in interval: DateInterval) async throws -> SleepRecords {
        await readSources(in: interval).records
    }

    /// The archive tells the user if a source failed before they save a CSV.
    /// An empty Health query can also mean no permission, which iOS does not reveal.
    func readSources(in interval: DateInterval) async -> (records: SleepRecords, incomplete: Bool) {
        var combined = SleepRecords()
        var incomplete = false
        for store in stores {
            do { combined = combined + (try await store.records(in: interval)) }
            catch { incomplete = true }
        }
        return (combined, incomplete)
    }

    /// Raw records for the `dayCount` calendar days ending on the day containing `now`, and that day range.
    func records(days dayCount: Int, endingAt now: Date,
                 calendar: Calendar) async throws -> (records: SleepRecords, firstDay: Date, lastDay: Date) {
        let lastDay = calendar.startOfDay(for: now)
        let firstDay = calendar.startOfDay(offsetBy: 1 - dayCount, from: lastDay)
        // An episode that ends on the first day can start the evening before.
        let queryStart = calendar.startOfDay(offsetBy: -1, from: firstDay)
        let records = try await records(in: DateInterval(start: queryStart, end: max(queryStart, now)))
        return (records, firstDay, lastDay)
    }

    /// Merged history for the `dayCount` calendar days ending on the day containing `now`.
    func history(days dayCount: Int, endingAt now: Date, calendar: Calendar,
                 fallAsleepAllowance: TimeInterval = 0) async throws -> SleepHistoryView {
        let range = try await records(days: dayCount, endingAt: now, calendar: calendar)
        // Stores return overlaps. A later wake is still unknown at this cutoff.
        // Filter before merging so it cannot absorb an already completed episode.
        var completed = range.records
        completed.samples.removeAll { $0.interval.end > now }
        return SleepHistoryView(records: completed, firstDay: range.firstDay, lastDay: range.lastDay,
                                calendar: calendar, fallAsleepAllowance: fallAsleepAllowance)
    }
}

/// Merged episodes and per-day records over a range, as the UI reads them.
struct SleepHistoryView: Sendable {
    var episodes: [SleepEpisode]
    var days: [SleepDay]
    /// The same days as time in bed, before the time to fall asleep is taken off (SCIENCE.md section 4.2).
    var bedDays: [SleepDay]
    var noSleepDays: Set<Date>
    var detectedNoSleepDays: Set<Date>

    init(records: SleepRecords, firstDay: Date, lastDay: Date, calendar: Calendar, fallAsleepAllowance: TimeInterval = 0) {
        func days(from episodes: [SleepEpisode]) -> [SleepDay] {
            DayAssigner.days(from: episodes, noSleepDays: records.noSleepDays, detectedNoSleepDays: records.detectedNoSleepDays,
                             firstDay: firstDay, lastDay: lastDay, calendar: calendar)
        }
        episodes = EpisodeMerger.episodes(from: records.samples, fallAsleepAllowance: fallAsleepAllowance)
        noSleepDays = records.noSleepDays
        detectedNoSleepDays = records.detectedNoSleepDays
        self.days = days(from: episodes)
        bedDays = fallAsleepAllowance > 0 ? days(from: EpisodeMerger.episodes(from: records.samples)) : self.days
    }
}
