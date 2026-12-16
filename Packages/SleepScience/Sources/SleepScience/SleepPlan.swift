import Foundation

/// A scheduling aid, separate from estimates of actual sleep and circadian phase.
/// Weekdays are Calendar weekday values on the date of waking.
public struct SleepPlan: Sendable {
    public struct Preferences: Equatable, Sendable {
        /// No fixed time means follow recent history when available.
        public var fixedWake: ClockTime?
        /// Self-reported wake time used only when there is too little recent history.
        public var usualWake: ClockTime?
        public var weekdayWakes: [Int: ClockTime]

        public init(fixedWake: ClockTime? = nil, usualWake: ClockTime? = nil, weekdayWakes: [Int: ClockTime] = [:]) {
            self.fixedWake = fixedWake
            self.usualWake = usualWake
            self.weekdayWakes = weekdayWakes
        }
    }

    public struct Night: Sendable, Equatable {
        public enum Source: Sendable { case recent, usual, fixed, weekday }
        public let bed: Date
        public let wake: Date
        public let source: Source
        public let requestedWake: ClockTime
        public var windDown: Date { bed.addingTimeInterval(-DisplayConventions.windDownLead) }
    }

    public let routine: HabitualSchedule
    public let targetHours: Double
    public let allowanceMinutes: Int
    public let includesEstimates: Bool
    public let nightsUsed: Int
    private let now: Date
    private let calendar: Calendar
    private let nightResolvedToday: Bool

    public init(days: [SleepDay], now: Date, calendar: Calendar, targetHours: Double, allowanceMinutes: Int) {
        self.now = now
        self.calendar = calendar
        self.targetHours = targetHours
        self.allowanceMinutes = allowanceMinutes
        let today = calendar.startOfDay(for: now)
        // Unlike the phase heuristic, planning must not silently carry an old routine forward.
        let first = calendar.date(byAdding: .day, value: 1 - DisplayConventions.habitualWindowDays, to: today)!
        let recent = days.filter { day in
            day.day >= first && day.day <= today && !day.mainSleep.isEmpty && day.mainSleep.allSatisfy { $0.end <= now }
        }
        routine = HabitualSchedule.from(days: recent, through: today, calendar: calendar)
        nightsUsed = recent.count
        includesEstimates = recent.contains { $0.mainSleep.contains { $0.quality == .estimated } }
        // An explicit or detected all-nighter resolves the date but supplies no observed wake time.
        nightResolvedToday = recent.contains { $0.day == today } || days.contains { $0.day == today && $0.noSleepMarked }
    }

    /// Next seven local wake dates. Subtract actual elapsed time so the wake goal
    /// and duration survive clock changes. A skipped wake time moves to the next valid time.
    public func week(_ preferences: Preferences, previewTargetHours: Double? = nil) -> [Night] {
        let duration = (previewTargetHours ?? targetHours) * 3600 + Double(allowanceMinutes) * 60
        let today = calendar.startOfDay(for: now)
        func night(_ offset: Int) -> Night? {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let weekday = calendar.component(.weekday, from: day)
            let time: ClockTime
            let source: Night.Source
            if let chosen = preferences.weekdayWakes[weekday] {
                (time, source) = (chosen, .weekday)
            } else if let chosen = preferences.fixedWake {
                (time, source) = (chosen, .fixed)
            } else if !routine.isDefault {
                (time, source) = (routine.wake, .recent)
            } else if let reported = preferences.usualWake {
                (time, source) = (reported, .usual)
            } else { return nil }
            guard let wake = time.on(day: day, in: calendar), calendar.isDate(wake, inSameDayAs: day) else { return nil }
            let bed = wake.addingTimeInterval(-duration)
            return Night(bed: bed, wake: wake, source: source, requestedWake: time)
        }
        let start = nightResolvedToday || (night(0)?.wake ?? .distantPast) <= now ? 1 : 0
        return (start..<(start + 7)).compactMap(night)
    }

    /// Match by wake date, even when bedtime falls after midnight. A distant
    /// weekday exception is never borrowed to populate today's agenda.
    public func night(after forecast: DayForecast, preferences: Preferences) -> Night? {
        guard let next = calendar.date(byAdding: .day, value: 1, to: forecast.day) else { return nil }
        return week(preferences).first { calendar.isDate($0.wake, inSameDayAs: next) }
    }
}
