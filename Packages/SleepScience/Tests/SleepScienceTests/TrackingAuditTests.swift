import Foundation
import Testing
@testable import SleepScience

/// Exhaustive positions of one interruption, in five-minute increments.
/// This checks the tracking rules against known intervals, not a sample of people.
struct TrackingAuditTests {
    private let clock = TestClock()

    @Test func singleInterruptionSweep() throws {
        let ordinary = clock.date(2026, 5, 2, 7)
        let spring = clock.date(2026, 3, 8, 7)
        let fall = clock.date(2026, 11, 1, 7)
        let histories = [(ordinary, 60), (ordinary, 120), (spring, 420), (ordinary, 480), (fall, 540)]
        print("minutes,gap,positions,exact,zeros,missing,over_60_min_short,max_shortfall_min")
        var positions = 0
        for (wake, length) in histories {
            let day = clock.calendar.startOfDay(for: wake)
            let start = wake.addingTimeInterval(-Double(length * 60))
            let reference = DateInterval(start: start, end: wake)
            if length >= 420 {
                #expect(ClockTime(of: start, in: clock.calendar) == ClockTime(hour: 23, minute: 0))
            }
            let window = try #require(NightDetector.window(forNightEndingOn: day, calendar: clock.calendar))
            let moving = MotionRecord(start: window.start, state: .moving)
            let still = MotionRecord(start: start, state: .still)
            let up = MotionRecord(start: wake, state: .moving)
            func detect(_ records: [MotionRecord], _ steps: [StepSlice] = []) -> NightDetection {
                NightDetector.detect(nightEndingOn: day, activity: records, steps: steps,
                                     habitualWake: ClockTime(hour: 7, minute: 0), now: window.end,
                                     calendar: clock.calendar)
            }
            #expect(detect([moving, still, up]) == .night(reference))
            for gap in [5, 10, 15, 20, 30] {
                var count = 0, exact = 0, zeros = 0, missing = 0, overHour = 0, worst = 0
                for before in stride(from: 0, through: length - gap, by: 5) {
                    let after = length - before - gap
                    let left = start.addingTimeInterval(Double(before * 60))
                    let right = wake.addingTimeInterval(-Double(after * 60))
                    var activity = [moving]
                    if before > 0 { activity += [still, MotionRecord(start: left, state: .moving)] }
                    if after > 0 { activity += [MotionRecord(start: right, state: .still), up] }
                    let slices = (0..<(gap / 5)).map { i in
                        StepSlice(interval: DateInterval(start: left.addingTimeInterval(Double(i * 300)),
                                                        duration: 300), steps: 1)
                    }
                    // The same one-step conflicts now preserve an entirely stationary night.
                    #expect(detect([moving, still, up], slices) == .night(reference))
                    let walking = slices.map { StepSlice(interval: $0.interval, steps: 2) }
                    // Two distinct paths for real interruptions must still give the same endpoints.
                    let result = detect(activity)
                    let viaSteps = detect([moving, still, up], walking)
                    let expected = singleGapResult(reference, before: before, gap: gap, after: after)
                    #expect(result == expected, "length \(length), gap \(gap), offset \(before)")
                    #expect(viaSteps == expected, "length \(length), gap \(gap), offset \(before)")
                    let extended = singleGapResult(reference, before: before, gap: gap, after: after, joinBelow: 60)
                    for (records, steps) in [(activity, []), ([moving, still, up], walking)] {
                        let replay = try #require(NightDetector.replay(nightEndingOn: day, activity: records,
                                                                       steps: steps, now: window.end,
                                                                       calendar: clock.calendar))
                        #expect(replay.standard == expected)
                        #expect(replay.longerGap == extended)
                    }
                    count += 1
                    switch result {
                    case .noSleep: zeros += 1
                    case .undecided: missing += 1
                    case .night(let interval):
                        if interval == reference { exact += 1 }
                        let shortfall = length - Int(interval.duration / 60)
                        if shortfall > 60 { overHour += 1 }
                        worst = max(worst, shortfall)
                    }
                }
                positions += count
                let maximum = count == zeros + missing ? "NA" : String(worst)
                print("\(length),\(gap),\(count),\(exact),\(zeros),\(missing),\(overHour),\(maximum)")
            }
        }
        #expect(positions == 1565)
    }

    /// Direct two-piece solution of SCIENCE.md 3.1. Deliberately independent
    /// of the interval operations and constants used by the production detector.
    private func singleGapResult(_ reference: DateInterval, before: Int, gap: Int, after: Int,
                                 joinBelow: Int = 15) -> NightDetection {
        if gap < joinBelow && min(before, after) > 30 { return .night(reference) }
        guard max(before, after) >= 60 else { return .noSleep(provisional: false) }
        if before >= after {
            return .night(DateInterval(start: reference.start, duration: Double(before * 60)))
        }
        return .night(DateInterval(start: reference.end.addingTimeInterval(-Double(after * 60)), end: reference.end))
    }

    @Test func pairedReplayRequiresAClosedWindowAndUsesStrictCutoffs() throws {
        let day = clock.day(2026, 5, 2)
        let cutoff = clock.date(2026, 5, 2, 14)
        let start = clock.date(2026, 5, 1, 23)
        let gapStart = clock.date(2026, 5, 2, 1)
        let end = clock.date(2026, 5, 2, 7)
        let whole = NightDetection.night(DateInterval(start: start, end: end))
        for seconds in [899, 900, 3599, 3600] {
            let resume = gapStart.addingTimeInterval(Double(seconds))
            let short = NightDetection.night(DateInterval(start: resume, end: end))
            let activity = [MotionRecord(start: start, state: .still), MotionRecord(start: gapStart, state: .moving),
                            MotionRecord(start: resume, state: .still), MotionRecord(start: end, state: .moving)]
            #expect(NightDetector.replay(nightEndingOn: day, activity: activity, steps: [],
                                         now: cutoff.addingTimeInterval(-1), calendar: clock.calendar) == nil)
            let result = try #require(NightDetector.replay(nightEndingOn: day, activity: activity, steps: [],
                                                           now: cutoff, calendar: clock.calendar))
            #expect(result.standard == (seconds < 900 ? whole : short))
            #expect(result.longerGap == (seconds < 3600 ? whole : short))
        }
    }

    @Test func longerBridgeCanLoseAnOtherwiseValidNight() throws {
        // A 19:00–22:15 stretch on a desk connects to 22:30–00:00.
        // The combined midpoint is too early. A longer gap is not always better.
        let day = clock.day(2026, 5, 2)
        let bed = clock.date(2026, 5, 1, 22, 30)
        let activity = [
            MotionRecord(start: clock.date(2026, 5, 1, 18), state: .moving),
            MotionRecord(start: clock.date(2026, 5, 1, 19), state: .still),
            MotionRecord(start: clock.date(2026, 5, 1, 22, 15), state: .moving),
            MotionRecord(start: bed, state: .still), MotionRecord(start: day, state: .moving)
        ]
        let replay = try #require(NightDetector.replay(nightEndingOn: day, activity: activity, steps: [],
                                                        now: clock.date(2026, 5, 2, 14), calendar: clock.calendar))
        #expect(replay.standard == .night(DateInterval(start: bed, end: day)))
        #expect(replay.longerGap == .noSleep(provisional: false))
    }
}
