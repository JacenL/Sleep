import Foundation

/// Turns recorded sleep days into model input, filling nights with no data (SCIENCE.md section 4,
/// "Initial condition" and "Nights with no data").
public enum SleepHistory {
    /// A night of exactly `sleepNeedHours` ending at the habitual wake time on `day`. Used for days with no data
    /// and for the rested reference simulation.
    public static func habitualNight(on day: Date, schedule: HabitualSchedule, sleepNeedHours: Double,
                                     calendar: Calendar) -> DateInterval? {
        guard let wake = schedule.wake.on(day: day, in: calendar) else { return nil }
        return DateInterval(start: wake.addingTimeInterval(-sleepNeedHours * 3600), end: wake)
    }

    /// Model input for `days`, which must cover the whole simulated range. Days whose night is unknown (no data,
    /// or naps only) get a habitual night alongside any naps, and output from that night until the next recorded
    /// main sleep is marked low-confidence. A night marked "I didn't sleep" is known and is not filled.
    public static func modelInput(days: [SleepDay], schedule: HabitualSchedule, sleepNeedHours: Double,
                                  acrophaseHours: Double, calendar: Calendar) -> AlertnessInput {
        let recorded = IntervalMath.union(days.flatMap { $0.episodes.flatMap(\.fragments) })
        let recordedNights = days.flatMap(\.mainSleep).sorted { $0.start < $1.start }
        let filled = days.filter { !$0.hasNightData }.compactMap {
            habitualNight(on: $0.day, schedule: schedule, sleepNeedHours: sleepNeedHours, calendar: calendar)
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
        return input
    }
}
