import Foundation
import SleepScience

/// A shared horizontal axis for rows of nights, in elapsed hours from the midnight that starts each wake date.
/// It spans what was recorded, so a late sleeper's morning isn't cut off at noon, and elapsed time keeps the two
/// occurrences of a repeated hour apart.
struct NightAxis: Equatable {
    let lower: Double
    let upper: Double

    /// Whole hours around every interval, and never less than 12 hours so one short night doesn't fill the row.
    init(_ intervals: [(day: Date, interval: DateInterval)], calendar: Calendar) {
        let starts = intervals.map { Self.hours($0.interval.start, from: $0.day, calendar) }
        let ends = intervals.map { Self.hours($0.interval.end, from: $0.day, calendar) }
        guard let first = starts.min(), let last = ends.max() else {
            (lower, upper) = (-3, 10)
            return
        }
        let (low, high) = ((first - 0.25).rounded(.down), (last + 0.25).rounded(.up))
        let spare = max(0, 12 - (high - low))
        lower = low - (spare / 2).rounded(.down)
        upper = high + (spare / 2).rounded(.up)
    }

    static func hours(_ date: Date, from day: Date, _ calendar: Calendar) -> Double {
        date.timeIntervalSince(calendar.startOfDay(for: day)) / 3600
    }

    func position(hours: Double) -> Double { (hours - lower) / (upper - lower) }

    func span(_ interval: DateInterval, on day: Date, calendar: Calendar) -> Range<Double> {
        let start = min(1, max(0, position(hours: Self.hours(interval.start, from: day, calendar))))
        let end = min(1, max(0, position(hours: Self.hours(interval.end, from: day, calendar))))
        return start..<max(start, end)
    }

    /// The usual night as a band on one row. A bedtime later on the clock than the wake time belongs to the evening before.
    func span(from onset: ClockTime, to wake: ClockTime, on day: Date, calendar: Calendar) -> Range<Double>? {
        let before = calendar.startOfDay(offsetBy: -1, from: day)
        let crosses = onset.minutesSinceMidnight > wake.minutesSinceMidnight
        guard let start = onset.on(day: crosses ? before : day, in: calendar), let end = wake.on(day: day, in: calendar), start < end else { return nil }
        return span(DateInterval(start: start, end: end), on: day, calendar: calendar)
    }

    /// Two to five round clock hours, away from the edges so their labels fit.
    var ticks: [Int] {
        let inside = Int(lower.rounded(.up))...Int(upper.rounded(.down))
        for step in [2, 3, 4, 6] {
            let marks = inside.filter { $0 % step == 0 && position(hours: Double($0)) > 0.04 && position(hours: Double($0)) < 0.96 }
            if marks.count <= 5 { return marks }
        }
        return [0]
    }

    static func label(_ tick: Int) -> String {
        let day = Date(timeIntervalSinceReferenceDate: 0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = calendar.date(byAdding: .hour, value: (tick % 24 + 24) % 24, to: calendar.startOfDay(for: day))!
        var style = Date.FormatStyle(timeZone: .gmt).hour()
        style.locale = .autoupdatingCurrent
        return date.formatted(style)
    }
}
