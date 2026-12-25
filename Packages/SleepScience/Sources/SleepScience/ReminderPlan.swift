import Foundation

public struct ReminderPreferences: Sendable, Codable, Equatable {
    public var enabled: Set<EnergyEvent.Kind>
    public var quietHours: QuietHours?
    /// How many times a day to ask for an alertness rating. Zero is off. Capped by
    /// `CheckInPlan.maximumPerDay`, and the times are chosen in `CheckInPlan`.
    public var checkInsPerDay: Int

    /// True when anything here needs permission to send a notification.
    public var wantsNotifications: Bool { !enabled.isEmpty || checkInsPerDay > 0 }

    public init(enabled: Set<EnergyEvent.Kind> = [], quietHours: QuietHours? = nil, checkInsPerDay: Int = 0) {
        self.enabled = enabled
        self.quietHours = quietHours
        self.checkInsPerDay = checkInsPerDay
    }

    /// Written by hand so that preferences stored before check-ins existed still decode. The
    /// synthesized decoder would throw on the missing key, and the caller would fall back to
    /// empty preferences, silently switching off reminders someone had set up.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Set<EnergyEvent.Kind>.self, forKey: .enabled) ?? []
        quietHours = try container.decodeIfPresent(QuietHours.self, forKey: .quietHours)
        checkInsPerDay = try container.decodeIfPresent(Int.self, forKey: .checkInsPerDay) ?? 0
    }

    /// Local wall times. Start inclusive, end exclusive, equal endpoints silence the whole day.
    public struct QuietHours: Sendable, Codable, Equatable {
        public let start: ClockTime
        public let end: ClockTime

        public init(start: ClockTime, end: ClockTime) {
            self.start = start
            self.end = end
        }

        public func contains(_ time: ClockTime) -> Bool {
            if start < end { return time >= start && time < end }
            return time >= start || time < end
        }
    }
}

/// A one-shot reminder, with no sleep records or scores in its payload.
public struct SleepReminder: Sendable, Equatable, Hashable {
    public let kind: EnergyEvent.Kind
    public let date: Date
    public init(kind: EnergyEvent.Kind, date: Date) {
        self.kind = kind
        self.date = date
    }

    /// Run v1 for each waking date touched by the rolling window. Tomorrow's
    /// missing sleep follows the same assumptions as the dashboard. Plans only
    /// move the behavioral prompt and silence reminders during planned rest.
    public static func upcoming(days: [SleepDay], plan: SleepPlan, preferences: SleepPlan.Preferences,
                                reminders: ReminderPreferences, circadianType: IngreCircadianType? = nil,
                                now: Date, calendar: Calendar, estimates: SleepEstimates = .off,
                                fallAsleepAllowance: TimeInterval = 0, shortTerm: ShortTermEstimates = .off) -> [Self] {
        guard !reminders.enabled.isEmpty else { return [] }
        let today = calendar.startOfDay(for: now)
        let end = now.addingTimeInterval(DisplayConventions.reminderHorizon)
        let nights = plan.week(preferences)
        let hasHistory = days.suffix(DisplayConventions.debtWindowDays).contains(where: \.hasNightData)
        let routine = HabitualSchedule.from(days: days, through: today, calendar: calendar)
        let habitualSleep = ReminderPreferences.QuietHours(start: routine.onset, end: routine.wake)
        let knownSleep = days.flatMap { $0.episodes.flatMap(\.fragments) }
        var result = Set<Self>()
        func consider(_ kind: EnergyEvent.Kind, at date: Date) {
            guard reminders.enabled.contains(kind), date > now, date <= end else { return }
            let time = ClockTime(of: date, in: calendar)
            guard reminders.quietHours?.contains(time) != true,
                  routine.isDefault || !habitualSleep.contains(time),
                  !nights.contains(where: { date >= $0.bed && date < $0.wake }),
                  !knownSleep.contains(where: { date >= $0.start && date < $0.end }) else { return }
            result.insert(Self(kind: kind, date: date))
        }

        // A chosen wake time supports a bedtime reminder even before the first night.
        if !hasHistory {
            for night in nights { consider(.windDown, at: night.windDown) }
        } else {
            let forecaster = EnergyForecaster(circadianType: circadianType, sleepNeedHours: plan.targetHours,
                                              calendar: calendar, estimates: estimates,
                                              fallAsleepAllowance: fallAsleepAllowance, shortTerm: shortTerm)
            let episodes = days.flatMap(\.episodes)
            let explicit = Set(days.filter { $0.noSleepMarked && !$0.noSleepDetected }.map(\.day))
            let detected = Set(days.filter(\.noSleepDetected).map(\.day))
            // Include yesterday for a waking day that extends past midnight.
            var day = calendar.startOfDay(offsetBy: -1, from: today)
            while day <= end {
                let forecast = forecaster.forecast(episodes: episodes, noSleepDays: explicit,
                                                   detectedNoSleepDays: detected, for: day)
                let night = plan.night(after: forecast, preferences: preferences)
                for event in forecast.displayedEvents(for: night) {
                    consider(event.kind, at: event.time)
                }
                day = calendar.startOfDay(offsetBy: 1, from: day)
            }
        }
        return result.sorted { $0.date == $1.date ? $0.kind.rawValue < $1.kind.rawValue : $0.date < $1.date }
    }
}
