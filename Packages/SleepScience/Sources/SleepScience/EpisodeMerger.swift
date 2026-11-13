import Foundation

/// Turns overlapping raw samples from several sources into sleep episodes (SCIENCE.md section 3, rules 1–5a).
public enum EpisodeMerger {
    private typealias Piece = (interval: DateInterval, quality: SleepEpisode.Quality, origins: Set<SleepSample.Origin>)

    public static func episodes(from samples: [SleepSample],
                                joinGap: TimeInterval = DisplayConventions.fragmentJoinGap) -> [SleepEpisode] {
        let typed = IntervalMath.union(samples.filter { $0.origin == .typed }.map(\.interval))
        let healthKit = samples.filter { $0.origin == .healthKit }
        let asleep = IntervalMath.union(healthKit.filter { $0.kind == .asleep }.map(\.interval))
        let awake = IntervalMath.union(healthKit.filter { $0.kind == .awake }.map(\.interval))
        let inBed = IntervalMath.union(healthKit.filter { $0.kind == .inBed }.map(\.interval))
        let phoneSamples = samples.filter(\.origin.isTimeInBed)
        let phone = IntervalMath.union(phoneSamples.map(\.interval))

        // Rule 2: union of asleep minus awake. Rule 5: typed entries replace everything they overlap.
        let recorded = IntervalMath.subtract(IntervalMath.subtract(asleep, awake), typed)

        // Rules 1 and 5a: a time-in-bed session counts only if no asleep sample falls inside it, and phone-only
        // sessions take precedence over HealthKit in-bed for the same time. Rule 4: both count as sleep without
        // correction, flagged as estimated.
        let phoneUsed = IntervalMath.subtract(phone.filter { !IntervalMath.overlapsAny($0, asleep) }, typed)
        let inBedUsed = IntervalMath.subtract(inBed.filter { !IntervalMath.overlapsAny($0, asleep) },
                                              phoneUsed + typed)

        var pieces: [Piece] = recorded.map { ($0, .recorded, [.healthKit]) }
            + inBedUsed.map { ($0, .estimated, [.healthKit]) }
            + typed.map { ($0, .manual, [.typed]) }
        pieces += phoneUsed.map { interval in
            let origins = Set(phoneSamples.filter { IntervalMath.overlapsAny(interval, [$0.interval]) }.map(\.origin))
            return (interval, .estimated, origins)
        }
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

    /// Episodes shorter than 3 h ending between 10:00 and 20:00 local time are naps.
    public static func isNap(_ episode: SleepEpisode, in calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: episode.end)
        return episode.span.duration < DisplayConventions.napMaximumDuration
            && DisplayConventions.napEndHours.contains(hour)
    }

    /// One `SleepDay` for every calendar day from `firstDay` through `lastDay` inclusive, including days
    /// with no data. Episodes ending outside that range are ignored. `noSleepDays` are days whose night the user
    /// marked "I didn't sleep": their main sleep is dropped and their naps kept (rule 7).
    public static func days(from episodes: [SleepEpisode], noSleepDays: Set<Date> = [], firstDay: Date,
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
