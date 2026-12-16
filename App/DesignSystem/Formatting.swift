import Foundation

/// Copy-rule formats (DESIGN.md, "Copy rules").
enum Formatting {
    /// "7 h 25 min", "45 min", "8 h".
    static func duration(_ interval: TimeInterval) -> String {
        let minutes = Int((interval / 60).rounded())
        let h = minutes / 60
        let m = minutes % 60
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
        return date.formatted(.dateTime.weekday(.abbreviated)) + " · " + time(date)
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
