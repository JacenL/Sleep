import Foundation

/// One record of the phone's motion history: a state that holds from `start` until the next record.
public struct MotionRecord: Sendable, Hashable {
    /// `unclassified` is a Core Motion record with no flag set at all. Apple describes it as movement of no known
    /// type. On the owner's phone, long ones without steps were a phone lying in bed.
    public enum State: Sendable, Hashable { case still, moving, unclassified, unknown }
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
    /// Raise only for changes that should reopen recent nights. The stationary step exception is prospective.
    /// 2: five-minute smoothing, and long step-free unclassified stretches count as still.
    public static let ruleVersion = 2

    /// The search window for the night ending on `day`.
    public static func window(forNightEndingOn day: Date, calendar: Calendar) -> DateInterval? {
        let dayStart = calendar.startOfDay(for: day)
        guard let eveningBefore = calendar.date(byAdding: .day, value: -1, to: dayStart),
              let start = DisplayConventions.detectionSearchStart.on(day: eveningBefore, in: calendar),
              let end = DisplayConventions.detectionSearchEnd.on(day: dayStart, in: calendar), end > start
        else { return nil }
        return DateInterval(start: start, end: end)
    }

    /// The night a detected stretch was found for. It can end before midnight, in the evening part of the next day's
    /// search window, so the day it ends on is not enough. After travel an ordinary night can end in the evening too,
    /// but it then starts before that window opens.
    public static func night(of stretch: DateInterval, calendar: Calendar) -> Date {
        let endDay = calendar.startOfDay(for: stretch.end)
        let next = calendar.startOfDay(offsetBy: 1, from: endDay)
        guard let window = window(forNightEndingOn: next, calendar: calendar) else { return endDay }
        return stretch.start >= window.start ? next : endDay
    }

    /// Detection applies only when the night has no data from a higher-ranked source: no hand marker, and no main
    /// sleep other than HealthKit in-bed and short entries. `day` must be built without detected records.
    public static func needsDetection(_ day: SleepDay) -> Bool {
        !day.noSleepMarked && day.mainSleep.allSatisfy { DayAssigner.isHealthKitInBedOnly($0) || isShortEntry($0) }
    }

    /// Typed or logged sleep too short to stand for the night by itself (section 3.1, "Short entries").
    public static func isShortEntry(_ episode: SleepEpisode) -> Bool {
        episode.origins.isSubset(of: [.typed, .automation])
            && episode.span.duration < DisplayConventions.napMaximumDuration
    }

    /// Whether typed or logged main sleep replaces `night`, which motion found for the date that sleep ends on.
    /// A short entry does so only where something typed in it overlaps the night. A logged one may be a mistaken tap.
    /// `typed` holds the typed entries, since an episode can join typed and logged sleep.
    public static func replaces(_ entered: SleepEpisode, typed: [DateInterval], night: DateInterval) -> Bool {
        !isShortEntry(entered) || typed.contains {
            IntervalMath.overlapsAny($0, [entered.span]) && IntervalMath.overlapsAny($0, [night])
        }
    }

    /// `activity` must be sorted by start; the last record holds until the window ends or `now`. `steps` may be
    /// any slices. See walkingIntervals for the stationary exception. `habitualWake` sets when "no sleep" becomes provisional.
    public static func detect(nightEndingOn day: Date, activity: [MotionRecord], steps: [StepSlice],
                              habitualWake: ClockTime, now: Date, calendar: Calendar) -> NightDetection {
        evaluate(day, activity, steps, habitualWake, now, calendar, bridgeGap: DisplayConventions.detectionBridgeGap)
    }

    /// The night as it stands when the app is opened in the morning, before 15 minutes of movement have confirmed the
    /// waking (SCIENCE.md 3.1, "Opening the app in the morning"). Someone with the app open is up, so the night ends no
    /// later than `opened`. Always provisional: ask `detect` first, and ask again while the window is open.
    /// Nil where the opening says nothing about waking. Before the usual mid-sleep it may be the last look at the phone
    /// before bed, and a still stretch short enough to be a nap may be a phone lying beside someone who is up.
    public static func nightSoFar(nightEndingOn day: Date, activity: [MotionRecord], steps: [StepSlice],
                                  opened: Date, schedule: HabitualSchedule, calendar: Calendar) -> DateInterval? {
        guard let window = window(forNightEndingOn: day, calendar: calendar), window.contains(opened), opened < window.end,
              let middle = [window.start, window.end].compactMap({ schedule.midSleep.on(day: $0, in: calendar) })
                  .first(where: window.contains), opened >= middle,
              case .night(let night) = evaluate(day, activity, steps, schedule.wake, opened, calendar,
                                                bridgeGap: DisplayConventions.detectionBridgeGap, isUp: true),
              night.duration >= DisplayConventions.napMaximumDuration
        else { return nil }
        return night
    }

    /// Run a paired diary check only on completed windows. The public automatic
    /// detector has no parameter that could switch it to the comparison rule.
    public static func replay(nightEndingOn day: Date, activity: [MotionRecord], steps: [StepSlice],
                              now: Date, calendar: Calendar) -> (standard: NightDetection, longerGap: NightDetection)? {
        guard let window = window(forNightEndingOn: day, calendar: calendar), now >= window.end else { return nil }
        // The wake preference matters only to provisional zeros, never a closed window.
        let wake = DisplayConventions.defaultHabitualWake
        let standard = detect(nightEndingOn: day, activity: activity, steps: steps, habitualWake: wake,
                              now: now, calendar: calendar)
        let longerGap = evaluate(day, activity, steps, wake, now, calendar,
                                 bridgeGap: DisplayConventions.comparisonBridgeGap)
        return (standard, longerGap)
    }

    /// Totals over a slice do not locate individual steps. A single reported step can recur
    /// throughout stationary activity and fragment a whole night (SCIENCE.md 3.1).
    static func walkingIntervals(_ steps: [StepSlice], activity: [MotionRecord], through end: Date) -> [DateInterval] {
        steps.compactMap { slice in
            guard slice.steps > 0 else { return nil }
            let span = slice.interval
            guard slice.steps == DisplayConventions.stationaryStepException,
                  span.duration == DisplayConventions.stepSliceLength,
                  span.end <= end else { return span }
            // Find the state in force at the left edge of this half-open slice.
            var low = 0, high = activity.count
            while low < high {
                let middle = low + (high - low) / 2
                if activity[middle].start <= span.start { low = middle + 1 } else { high = middle }
            }
            guard low > 0, activity[low - 1].state == .still else { return span }
            for record in activity[low...] {
                if record.start >= span.end { break }
                if record.state != .still { return span }
            }
            return nil
        }
    }

    private static func evaluate(_ day: Date, _ activity: [MotionRecord], _ steps: [StepSlice],
                                 _ habitualWake: ClockTime, _ now: Date, _ calendar: Calendar,
                                 bridgeGap: TimeInterval, isUp: Bool = false) -> NightDetection {
        guard let window = window(forNightEndingOn: day, calendar: calendar), now > window.start else {
            return .undecided
        }
        let searchEnd = min(window.end, now)
        let closed = now >= window.end

        let walking = walkingIntervals(steps, activity: activity, through: searchEnd)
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
                continue
            }
            covered += period.duration
            if record.state == .still {
                stationary.append(period)
            } else if record.state == .unclassified {
                // Measured over the whole record, even where it starts before the window.
                let quiet = IntervalMath.subtract([DateInterval(start: record.start, end: recordEnd)], walking)
                    .filter { $0.duration >= DisplayConventions.detectionUnclassifiedHold }
                stationary += quiet.compactMap { $0.intersection(with: period) }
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
        let search = DateInterval(start: window.start, end: searchEnd)
        // A nudge lasting seconds must not cut a block below the minimum length.
        let smoothed = IntervalMath.majority(of: confirmed + interior, within: search,
                                            window: DisplayConventions.detectionSmoothingWindow)
        // A clipped majority window can spill into unknown time. Section 3.1
        // permits continuity through a gap, but neither endpoint can rely on it.
        let still = smoothed.compactMap { span -> DateInterval? in
            let start = gaps.first { $0.start <= span.start && span.start < $0.end }?.end ?? span.start
            let end = gaps.first { $0.start < span.end && span.end <= $0.end }?.start ?? span.end
            return start < end ? DateInterval(start: start, end: end) : nil
        }

        var stretches: [DateInterval] = []
        for interval in still {
            // Short still spells are dropped before joining. One still under way may yet grow, so it is kept.
            let isOngoing = !closed && interval.end >= searchEnd
            guard isOngoing || interval.duration > DisplayConventions.detectionMinimumBlock else { continue }
            if let last = stretches.last, interval.start.timeIntervalSince(last.end) < bridgeGap {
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
        // Select before checking wake evidence. An earlier short stretch must not
        // stand in for a longer one that is still in progress.
        if let night = candidates.max(by: { $0.duration < $1.duration }) {
            if closed || isUp { return .night(night) }
            // A discarded still block or unknown tail cannot confirm waking.
            // Retained step slices count as movement, only up to the time of the query.
            let moving = IntervalMath.subtract([search], still + gaps)
            let hasMovement = IntervalMath.union(moving + walking).contains {
                min($0.end, searchEnd).timeIntervalSince(max($0.start, night.end)) >= DisplayConventions.detectionBridgeGap
            }
            return hasMovement ? .night(night) : .undecided
        }

        let coverage = covered / searchEnd.timeIntervalSince(window.start)
        guard coverage >= DisplayConventions.detectionCoverageThreshold else { return .undecided }

        if closed { return .noSleep(provisional: false) }
        if let wake = habitualWake.on(day: calendar.startOfDay(for: day), in: calendar),
           now >= wake.addingTimeInterval(DisplayConventions.provisionalNoSleepDelay) {
            return .noSleep(provisional: true)
        }
        return .undecided
    }

    /// A logged bedtime says the user was still up until then, not that they fell asleep at it. It can move a detected
    /// start later, never earlier. Nil when it does not belong to this night: after the night, before its search
    /// window, or so late that less than the shortest night would be left.
    public static func night(_ night: DateInterval, notBefore bedtime: Date, nightEndingOn day: Date, calendar: Calendar) -> DateInterval? {
        guard let window = window(forNightEndingOn: day, calendar: calendar), bedtime >= window.start,
              night.end.timeIntervalSince(bedtime) >= DisplayConventions.detectionMinimumDuration else { return nil }
        return DateInterval(start: max(night.start, bedtime), end: night.end)
    }

    /// Someone with the app open is up. Each evening use moves a detected start later, never earlier, so a phone that
    /// lay still beside a laptop doesn't count the evening as sleep. A use in the middle of the night changes nothing.
    /// `usualBedtime` is nil while too few nights are known.
    public static func night(_ night: DateInterval, afterAppUse uses: [Date], usualBedtime: ClockTime?,
                             nightEndingOn day: Date, calendar: Calendar) -> DateInterval {
        guard let window = window(forNightEndingOn: day, calendar: calendar) else { return night }
        let margin = DisplayConventions.appUseEveningMargin
        let usual = usualBedtime.flatMap { time in
            [window.start, window.end].compactMap { time.on(day: $0, in: calendar) }.first(where: window.contains)
        }
        var start = night.start
        for use in uses.sorted() where use > start {
            let evening = max(start, usual ?? start).addingTimeInterval(margin)
            guard use <= evening, night.end.timeIntervalSince(use) >= DisplayConventions.detectionMinimumDuration else { break }
            start = use
        }
        return DateInterval(start: start, end: night.end)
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
