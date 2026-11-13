import Foundation

/// One record of the phone's motion history: a state that holds from `start` until the next record.
/// "Still" means the phone reported itself stationary, or reported no estimate (for example, it was off).
public struct MotionRecord: Sendable, Hashable {
    public var start: Date
    public var isStill: Bool

    public init(start: Date, isStill: Bool) {
        self.start = start
        self.isStill = isStill
    }
}

/// Proposes a candidate night from phone motion (SCIENCE.md section 3.1). A **display convention**: a still phone
/// is not evidence of sleep, so the result is only ever a suggestion for the user to confirm, and must be worded
/// as "your phone was still", never "you slept".
public enum NightSuggester {
    /// The longest still stretch, after bridging short movement, that is long enough and centred overnight,
    /// within the search window for the night ending on `day`. `records` must be sorted by start; the last one
    /// holds until the search window ends or `now`, whichever is earlier. Nil when nothing qualifies.
    public static func suggestion(forNightEndingOn day: Date, records: [MotionRecord], now: Date,
                                  calendar: Calendar) -> DateInterval? {
        let dayStart = calendar.startOfDay(for: day)
        guard let eveningBefore = calendar.date(byAdding: .day, value: -1, to: dayStart),
              let searchStart = DisplayConventions.suggestionSearchStart.on(day: eveningBefore, in: calendar),
              let searchEndOfDay = DisplayConventions.suggestionSearchEnd.on(day: dayStart, in: calendar)
        else { return nil }
        let searchEnd = min(searchEndOfDay, now)
        guard searchEnd > searchStart else { return nil }

        var still: [DateInterval] = []
        for (index, record) in records.enumerated() where record.isStill {
            let recordEnd = index + 1 < records.count ? records[index + 1].start : searchEnd
            let start = max(record.start, searchStart)
            let end = min(recordEnd, searchEnd)
            if end > start { still.append(DateInterval(start: start, end: end)) }
        }

        var stretches: [DateInterval] = []
        for interval in IntervalMath.union(still) {
            if let last = stretches.last,
               interval.start.timeIntervalSince(last.end) < DisplayConventions.suggestionBridgeGap {
                stretches[stretches.count - 1] = DateInterval(start: last.start, end: interval.end)
            } else {
                stretches.append(interval)
            }
        }

        return stretches
            .filter { $0.duration >= DisplayConventions.suggestionMinimumDuration && isOvernight(midpoint(of: $0), calendar) }
            .max { $0.duration < $1.duration }
    }

    private static func midpoint(of interval: DateInterval) -> Date {
        interval.start.addingTimeInterval(interval.duration / 2)
    }

    private static func isOvernight(_ date: Date, _ calendar: Calendar) -> Bool {
        let time = ClockTime(of: date, in: calendar)
        return time >= DisplayConventions.suggestionMidpointFrom || time < DisplayConventions.suggestionMidpointUntil
    }
}
