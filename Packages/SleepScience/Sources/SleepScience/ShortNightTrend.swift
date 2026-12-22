import Foundation

/// How much repeated short nights are predicted to add up, day by day (SCIENCE.md section 4.2).
///
/// Every value is a difference from the paper's control group, eight hours in bed each night, on the same usual
/// wake time. The authors advise against reading the model's output as an absolute level.
public struct ShortNightTrend: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public var day: Date
        /// Extra lapses on a 10-minute PVT, averaged over the waking day. Below zero after longer nights.
        public var extraLapses: Double
        /// The night before was unknown and counted as eight hours in bed.
        public var isAssumed: Bool
        public var id: Date { day }
    }

    /// Up to 14 days, ending at the last known night.
    public let entries: [Entry]
    public var assumedNights: Int { entries.count(where: \.isAssumed) }

    /// `days` holds time in bed, with no time to fall asleep taken off. All of it is used, because the model is slow
    /// to forget. Nil without enough known nights among the ones shown.
    public static func compute(days: [SleepDay], now: Date, calendar: Calendar, model: McCauleyModel = .init()) -> ShortNightTrend? {
        guard let first = days.firstIndex(where: \.hasNightData), let last = days.lastIndex(where: \.hasNightData) else { return nil }
        let days = days[first...last]
        let shown = days.suffix(DisplayConventions.debtWindowDays)
        guard shown.count(where: \.hasNightData) >= DisplayConventions.shortNightMinimumNights else { return nil }

        let schedule = HabitualSchedule.from(days: Array(days), through: now, calendar: calendar)
        let hours = McCauleyParameters.controlHoursInBed
        let recorded = days.flatMap { $0.episodes.map(\.span) }
        let assumed = days.filter { !$0.hasNightData }.compactMap {
            SleepHistory.habitualNight(on: $0.day, schedule: schedule, sleepNeedHours: hours, calendar: calendar)
        }
        guard let before = calendar.date(byAdding: .day, value: -1, to: days[first].day),
              let usualWake = schedule.wake.on(day: before, in: calendar) else { return nil }
        let baseline = McCauleyModel.Baseline(lastWake: recorded.map(\.start).min().map { min($0, usualWake) } ?? usualWake,
                                              hoursInBed: hours)

        // Every day's average, and the same for the routine, whose waking days are all alike.
        let window = McCauleyParameters.dailyAverageWindow
        func span(from wake: Date) -> DateInterval {
            DateInterval(start: wake.addingTimeInterval(window.lowerBound * 3600), end: wake.addingTimeInterval(window.upperBound * 3600))
        }
        func average(_ samples: [LapseSample]) -> Double? {
            let awake = samples.filter { !$0.isAsleep }
            return awake.isEmpty ? nil : awake.reduce(0) { $0 + $1.lapses } / Double(awake.count)
        }
        let spans = shown.compactMap { day -> (SleepDay, DateInterval)? in
            guard let wake = day.mainSleep.map(\.end).max() ?? schedule.wake.on(day: day.day, in: calendar) else { return nil }
            return (day, span(from: wake))
        }
        guard let start = spans.map(\.1.start).min(), let end = spans.map(\.1.end).max() else { return nil }
        let step = DisplayConventions.sampleInterval
        let usual = span(from: baseline.lastWake)
        guard let routine = average(model.predict(sleep: [], baseline: baseline, calendar: calendar, from: usual.start, to: usual.end, step: step))
        else { return nil }
        let curve = model.predict(sleep: recorded + assumed, baseline: baseline, calendar: calendar,
                                  from: max(start, baseline.lastWake), to: end, step: step)
        let entries = spans.compactMap { day, span in
            average(curve.filter { span.contains($0.time) }).map {
                Entry(day: day.day, extraLapses: $0 - routine, isAssumed: !day.hasNightData)
            }
        }
        return ShortNightTrend(entries: entries)
    }
}
