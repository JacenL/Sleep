import Foundation

/// One record of the phone's motion history: a state that holds from `start` until the next record.
public struct MotionRecord: Sendable, Hashable {
    public enum State: Sendable, Hashable { case still, moving, unknown }
    public var start: Date
    public var state: State

    public init(start: Date, state: State) {
        self.start = start
        self.state = state
    }

    public init(start: Date, isStill: Bool) {
        self.init(start: start, state: isStill ? .still : .moving)
    }
}

/// Steps the phone counted over one slice of time.
public struct StepSlice: Sendable, Hashable {
    public var interval: DateInterval
    public var steps: Int

    public init(interval: DateInterval, steps: Int) {
        self.interval = interval
        self.steps = steps
    }
}

/// What detection concluded about one night (SCIENCE.md section 3.1, outcome table).
public enum NightDetection: Sendable, Hashable {
    /// A still stretch, logged as a motion-detected episode (time in bed).
    case night(DateInterval)
    /// History covers the window and has no qualifying stretch. Provisional until the search window closes.
    case noSleep(provisional: Bool)
    /// Nothing to record: history missing or too sparse, or the night is not decidable yet. Gap filling applies.
    case undecided
}

/// Automatic night detection from phone motion and steps (SCIENCE.md section 3.1). A **display convention**, not a
/// validated sleep-detection method: results are labelled "detected from phone motion · time in bed".
public enum NightDetector {
    /// The search window for the night ending on `day`.
    public static func window(forNightEndingOn day: Date, calendar: Calendar) -> DateInterval? {
        let dayStart = calendar.startOfDay(for: day)
        guard let eveningBefore = calendar.date(byAdding: .day, value: -1, to: dayStart),
              let start = DisplayConventions.detectionSearchStart.on(day: eveningBefore, in: calendar),
              let end = DisplayConventions.detectionSearchEnd.on(day: dayStart, in: calendar), end > start
        else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// Detection applies only when the night has no data from a higher-ranked source: no hand entry or hand
    /// marker, and no main sleep other than HealthKit in-bed. `day` must be built without detected records.
    public static func needsDetection(_ day: SleepDay) -> Bool {
        !day.noSleepMarked && day.mainSleep.allSatisfy(DayAssigner.isHealthKitInBedOnly)
    }

    /// `activity` must be sorted by start; the last record holds until the window ends or `now`. `steps` may be
    /// any slices; those with steps count as movement. `habitualWake` sets when "no sleep" becomes provisional.
    public static func detect(nightEndingOn day: Date, activity: [MotionRecord], steps: [StepSlice],
                              habitualWake: ClockTime, now: Date, calendar: Calendar) -> NightDetection {
        guard let window = window(forNightEndingOn: day, calendar: calendar), now > window.start else {
            return .undecided
        }
        let searchEnd = min(window.end, now)
        let closed = now >= window.end
        let gap = DisplayConventions.detectionBridgeGap

        let walking = steps.filter { $0.steps > 0 }.map(\.interval)
        var stationary: [DateInterval] = []
        var unknown: [DateInterval] = []
        var covered: TimeInterval = 0
        for (index, record) in activity.enumerated() {
            let recordEnd = index + 1 < activity.count ? activity[index + 1].start : searchEnd
            let start = max(record.start, window.start)
            let end = min(recordEnd, searchEnd)
            guard end > start else { continue }
            let period = DateInterval(start: start, end: end)
            if record.state == .unknown {
                unknown.append(period)
            } else {
                covered += period.duration
                if record.state == .still { stationary.append(period) }
            }
        }
        // Unknown can maintain continuity between stationary observations, but cannot
        // establish an endpoint or increase coverage for a zero-sleep decision.
        let confirmed = IntervalMath.subtract(stationary, walking)
        let starts = Set(confirmed.map(\.start))
        let ends = Set(confirmed.map(\.end))
        let gaps = IntervalMath.union(unknown)
        let interior = gaps.filter {
            ends.contains($0.start) && starts.contains($0.end) && !IntervalMath.overlapsAny($0, walking)
        }
        let still = IntervalMath.union(confirmed + interior)

        var stretches: [DateInterval] = []
        for interval in still {
            // Short still spells are dropped before joining. One still under way may yet grow, so it is kept.
            let isOngoing = !closed && interval.end >= searchEnd
            guard isOngoing || interval.duration > DisplayConventions.detectionMinimumBlock else { continue }
            if let last = stretches.last, interval.start.timeIntervalSince(last.end) < gap {
                stretches[stretches.count - 1] = DateInterval(start: last.start, end: interval.end)
            } else {
                stretches.append(interval)
            }
        }

        let candidates = stretches.filter {
            // Inferred continuity must not supply the one-hour minimum by itself.
            let observed = $0.duration - IntervalMath.overlapDuration($0, gaps)
            return observed >= DisplayConventions.detectionMinimumDuration && isOvernight(midpoint(of: $0), calendar)
        }
        // A stretch counts once it has ended and been followed by enough movement, or once the window has closed.
        let finished = candidates.filter { candidate in
            if closed { return true }
            // An unknown tail is not evidence that the user has picked up the phone.
            let after = DateInterval(start: candidate.end, end: searchEnd)
            return IntervalMath.subtract([after], gaps).contains { $0.duration >= gap }
        }
        if let night = finished.max(by: { $0.duration < $1.duration }) { return .night(night) }
        // Still lying still in a qualifying stretch: the night is not over yet.
        if candidates.count > finished.count { return .undecided }

        let coverage = covered / searchEnd.timeIntervalSince(window.start)
        guard coverage >= DisplayConventions.detectionCoverageThreshold else { return .undecided }

        if closed { return .noSleep(provisional: false) }
        if let wake = habitualWake.on(day: calendar.startOfDay(for: day), in: calendar),
           now >= wake.addingTimeInterval(DisplayConventions.provisionalNoSleepDelay) {
            return .noSleep(provisional: true)
        }
        return .undecided
    }

    /// Whether the night's search window has closed, so its decision is final.
    public static func isFinal(nightEndingOn day: Date, now: Date, calendar: Calendar) -> Bool {
        guard let window = window(forNightEndingOn: day, calendar: calendar) else { return true }
        return now >= window.end
    }

    private static func midpoint(of interval: DateInterval) -> Date {
        interval.start.addingTimeInterval(interval.duration / 2)
    }

    private static func isOvernight(_ date: Date, _ calendar: Calendar) -> Bool {
        let time = ClockTime(of: date, in: calendar)
        return time >= DisplayConventions.detectionMidpointFrom || time < DisplayConventions.detectionMidpointUntil
    }
}
