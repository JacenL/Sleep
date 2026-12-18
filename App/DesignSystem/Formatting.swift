import Foundation

/// Copy-rule formats (DESIGN.md, "Copy rules").
enum Formatting {
    private static func hoursAndMinutes(_ interval: TimeInterval) -> (hours: Int, minutes: Int) {
        let minutes = Int((interval / 60).rounded())
        return (minutes / 60, minutes % 60)
    }

    /// Month cells have less space, but must agree with the timeline at minute boundaries.
    static func compactDuration(_ interval: TimeInterval) -> String {
        let (hours, minutes) = hoursAndMinutes(interval)
        return String(format: "%d:%02d", hours, minutes)
    }

    /// "7 h 25 min", "45 min", "8 h".
    static func duration(_ interval: TimeInterval) -> String {
        let (h, m) = hoursAndMinutes(interval)
        switch (h, m) {
        case (0, _): return "\(m) min"
        case (_, 0): return "\(h) h"
        default: return "\(h) h \(m) min"
        }
    }

    /// Clock time in the user's locale format.
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// Include the weekday for planned moments across midnight.
    static func moment(_ date: Date, relativeTo reference: Date = .now) -> String {
        if Calendar.current.isDate(date, inSameDayAs: reference) { return time(date) }
        return date.formatted(.dateTime.weekday(.abbreviated)) + " " + time(date)
    }

    /// "Dec 17, 2026", for ranges that can cross a year.
    static func longDay(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
