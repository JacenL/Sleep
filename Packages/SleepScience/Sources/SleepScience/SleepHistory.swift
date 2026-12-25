import Foundation

/// Turns recorded sleep days into model input, filling nights with no data (SCIENCE.md section 4,
/// "Initial condition" and "Nights with no data").
public enum SleepHistory {
    /// A night of exactly `sleepNeedHours` ending at the habitual wake time on `day`. Used for days with no data
    /// and for the rested reference simulation.
    /// With `estimates.fillUnknownWithObserved` on, the length is what they usually sleep instead
    /// of the target (SCIENCE.md 3.3). The rested reference simulation always passes the target,
    /// since that one is a definition of rested, not a guess about a night.
    public static func habitualNight(on day: Date, schedule: HabitualSchedule, sleepNeedHours: Double,
                                     calendar: Calendar,
                                     estimates: SleepEstimates = .off) -> DateInterval? {
        guard let wake = schedule.wake.on(day: day, in: calendar) else { return nil }
        let hours = estimates.fillHours(target: sleepNeedHours, observed: schedule.observedHours)
        return DateInterval(start: wake.addingTimeInterval(-hours * 3600), end: wake)
    }

    /// Model input for `days`, which must cover the whole simulated range. Days whose night is unknown (no data,
    /// or naps only) get a habitual night alongside any naps, and output from that night until the next recorded
    /// main sleep is marked low-confidence. A night marked "I didn't sleep" is known and is not filled.
    /// `estimates` decides whether a detected interval is fed to the model as sleep or as the
    /// time asleep estimated from it (SCIENCE.md 3.2). The default is off; the app passes `.live`.
    /// `schedule` must be made with the same estimates, or a filled night is longer than a recorded one.
    public static func modelInput(days: [SleepDay], schedule: HabitualSchedule, sleepNeedHours: Double,
                                  acrophaseHours: Double, calendar: Calendar,
                                  estimates: SleepEstimates = .off,
                                  fallAsleepAllowance: TimeInterval = 0) -> AlertnessInput {
        let episodes = days.flatMap { day in
            day.mainSleep.map { estimates.asleepMainSleep($0, alreadyTrimmed: fallAsleepAllowance) } + day.naps
        }
        let recorded = IntervalMath.union(episodes.flatMap(\.fragments))
        let recordedNights = days.flatMap(\.mainSleep).sorted { $0.start < $1.start }
        // The estimated length applies from the first night we know. The days before it keep the
        // target as in v1. Unlike the ledger, the model can't wait for a night that isn't recorded
        // yet: it has to assume something, and the usual night is the better guess (SCIENCE.md 3.3).
        let firstKnownDay = days.first(where: \.hasNightData)?.day
        let mayFill = days.suffix(DisplayConventions.debtWindowDays)
            .count(where: \.hasNightData) >= DisplayConventions.debtFillMinimumNights
        let filled = days.filter { !$0.hasNightData }.compactMap { day -> DateInterval? in
            let afterFirst = mayFill && firstKnownDay.map { day.day > $0 } ?? false
            return habitualNight(on: day.day, schedule: schedule, sleepNeedHours: sleepNeedHours, calendar: calendar,
                                 estimates: afterFirst ? estimates : .off)
        }
        let rangeEnd = days.last.flatMap { calendar.date(byAdding: .day, value: 2, to: $0.day) } ?? .distantFuture
        let lowConfidence = filled.map { night -> DateInterval in
            // The next wake date's main sleep can start before the assumed wake.
            // Its first onset ends the warning even when the intervals overlap.
            let nextRecorded = recordedNights.first { $0.end > night.end }?.start ?? rangeEnd
            return DateInterval(start: night.start, end: max(night.start, nextRecorded))
        }
        var input = AlertnessInput(sleep: IntervalMath.union(recorded + filled), sleepNeedHours: sleepNeedHours,
                                   acrophaseHours: acrophaseHours, calendar: calendar, lowConfidence: lowConfidence)
        // When the first night was skipped, the first sleep might be a nap
        // days later, or absent. Preserve the wake before the skipped night.
        if let first = days.first, first.noSleepMarked,
           let previous = calendar.date(byAdding: .day, value: -1, to: first.day) {
            input.initialWake = schedule.wake.on(day: previous, in: calendar)
        }
        input.recordedWakes = Set(episodes.filter {
            $0.asleepDuration >= ShortTermEstimates.minimumSleep
        }.map(\.end))
        return input
    }
}
