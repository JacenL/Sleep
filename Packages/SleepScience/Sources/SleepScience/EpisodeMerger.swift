import Foundation

/// Turns overlapping raw samples from several sources into sleep episodes (SCIENCE.md section 3, rules 1–5a, and the
/// source ranking of section 3.1).
public enum EpisodeMerger {
    private typealias Piece = (interval: DateInterval, quality: SleepEpisode.Quality, origins: Set<SleepSample.Origin>)

    /// `fallAsleepAllowance` is the user's own setting (section 3.1): it trims the start of every phone-only record.
    public static func episodes(from samples: [SleepSample], fallAsleepAllowance: TimeInterval = 0,
                                joinGap: TimeInterval = DisplayConventions.fragmentJoinGap) -> [SleepEpisode] {
        let typed = IntervalMath.union(samples.filter { $0.origin == .typed }.map(\.interval))
        let healthKit = samples.filter { $0.origin == .healthKit }
        let asleep = IntervalMath.union(healthKit.filter { $0.kind == .asleep }.map(\.interval))
        let awake = IntervalMath.union(healthKit.filter { $0.kind == .awake }.map(\.interval))
        let inBed = IntervalMath.union(healthKit.filter { $0.kind == .inBed }.map(\.interval))

        func phone(_ origin: SleepSample.Origin) -> [DateInterval] {
            IntervalMath.union(samples.filter { $0.origin == origin }.compactMap { sample in
                let start = sample.interval.start.addingTimeInterval(max(0, fallAsleepAllowance))
                return start < sample.interval.end ? DateInterval(start: start, end: sample.interval.end) : nil
            })
        }

        // Rule 2: union of asleep minus awake. Rule 5: typed entries replace everything they overlap.
        let recorded = IntervalMath.subtract(IntervalMath.subtract(asleep, awake), typed)

        // Rules 1 and 5a, section 3.1: a time-in-bed session counts only if no asleep sample falls inside it.
        // Ranking among time-in-bed sources: automation, then motion-detected, then HealthKit in-bed. Rule 4: all
        // count as sleep without correction, flagged as estimated.
        func usable(_ intervals: [DateInterval], below higher: [DateInterval]) -> [DateInterval] {
            IntervalMath.subtract(intervals.filter { !IntervalMath.overlapsAny($0, asleep) }, higher + typed)
        }
        let automationUsed = usable(phone(.automation), below: [])
        let detectedUsed = usable(phone(.motionDetected), below: automationUsed)
        let inBedUsed = usable(inBed, below: automationUsed + detectedUsed)

        var pieces: [Piece] = recorded.map { ($0, .recorded, [.healthKit]) }
            + inBedUsed.map { ($0, .estimated, [.healthKit]) }
            + automationUsed.map { ($0, .estimated, [.automation]) }
            + detectedUsed.map { ($0, .estimated, [.motionDetected]) }
            + typed.map { ($0, .manual, [.typed]) }
        pieces.sort { $0.interval.start < $1.interval.start }

        // Rule 3: join fragments separated by less than `joinGap` of wake.
        var groups: [[Piece]] = []
        for piece in pieces {
            if let lastEnd = groups.last?.last?.interval.end,
               piece.interval.start.timeIntervalSince(lastEnd) < joinGap {
                groups[groups.count - 1].append(piece)
            } else {
                groups.append([piece])
            }
        }

        return groups.map { group in
            let qualities = Set(group.map(\.quality))
            let quality: SleepEpisode.Quality
            if qualities.contains(.estimated) {
                quality = .estimated
            } else if qualities == [.manual] {
                quality = .manual
            } else {
                quality = .recorded
            }
            return SleepEpisode(fragments: IntervalMath.union(group.map(\.interval)), quality: quality,
                                origins: group.reduce(into: []) { $0.formUnion($1.origins) })
        }
    }
}

/// Assigns episodes to calendar days (SCIENCE.md section 3, rule 6).
public enum DayAssigner {
    /// The start of the calendar day on which `episode` ends, in `calendar`'s time zone.
    public static func day(of episode: SleepEpisode, in calendar: Calendar) -> Date {
        calendar.startOfDay(for: episode.end)
    }

    /// The lowest-ranked kind of main sleep, which motion detection outranks (section 3.1).
    public static func isHealthKitInBedOnly(_ episode: SleepEpisode) -> Bool {
        episode.quality == .estimated && episode.origins == [.healthKit]
    }

    /// Episodes shorter than 3 h ending between 10:00 and 20:00 local time are naps.
    public static func isNap(_ episode: SleepEpisode, in calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: episode.end)
        return episode.span.duration < DisplayConventions.napMaximumDuration
            && DisplayConventions.napEndHours.contains(hour)
    }

    /// One `SleepDay` for every calendar day from `firstDay` through `lastDay` inclusive, including days
    /// with no data. Episodes ending outside that range are ignored. `noSleepDays` are days whose night the user
    /// marked "I didn't sleep": their main sleep is dropped and their naps kept (rule 7). `detectedNoSleepDays` are
    /// nights detection found not slept (section 3.1); they rank like motion-detected sleep, so they only replace
    /// HealthKit in-bed main sleep and are ignored where higher-ranked main sleep exists.
    public static func days(from episodes: [SleepEpisode], noSleepDays: Set<Date> = [],
                            detectedNoSleepDays: Set<Date> = [], firstDay: Date,
                            lastDay: Date, calendar: Calendar) -> [SleepDay] {
        let marked = Set(noSleepDays.map { calendar.startOfDay(for: $0) })
        var byDay: [Date: SleepDay] = [:]
        for day in marked {
            byDay[day] = SleepDay(day: day, noSleepMarked: true)
        }
        for episode in episodes {
            let day = day(of: episode, in: calendar)
            var entry = byDay[day] ?? SleepDay(day: day)
            if isNap(episode, in: calendar) {
                entry.naps.append(episode)
            } else if !entry.noSleepMarked {
                entry.mainSleep.append(episode)
            }
            byDay[day] = entry
        }
        for day in Set(detectedNoSleepDays.map { calendar.startOfDay(for: $0) }).subtracting(marked) {
            var entry = byDay[day] ?? SleepDay(day: day)
            guard entry.mainSleep.allSatisfy(isHealthKitInBedOnly) else { continue }
            entry.mainSleep = []
            entry.noSleepMarked = true
            entry.noSleepDetected = true
            byDay[day] = entry
        }

        var result: [SleepDay] = []
        var day = calendar.startOfDay(for: firstDay)
        let last = calendar.startOfDay(for: lastDay)
        while day <= last {
            result.append(byDay[day] ?? SleepDay(day: day))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }
}
