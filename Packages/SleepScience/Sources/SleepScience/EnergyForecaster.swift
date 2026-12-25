import Foundation

/// Everything the Today screen needs for one day, on the model's scale and as percentages.
public struct DayForecast: Sendable {
    public var day: Date
    /// Wake time that starts the waking day (recorded, or habitual when the night has no data).
    public var wake: Date
    /// Habitual bedtime that ends the waking day.
    public var bedtime: Date
    /// The waking day, every `DisplayConventions.sampleInterval`.
    public var curve: [AlertnessSample]
    public var events: [EnergyEvent]
    /// Peak of the rested reference simulation, on the model scale (SCIENCE.md section 6).
    public var referencePeak: Double
    /// "The most you are likely to reach today compared with a well-rested you." A display convention.
    public var todayPercent: Double
    /// The current point on the curve as a percentage, when `now` falls in the waking day.
    public var nowPercent: Double?
    public var sleepOnlyNowPercent: Double? = nil
    /// Exact pre-fill history behind this waking day, including the warm-up period.
    /// Keep assumed nights distinguishable from automatic zeros and time in bed.
    public var inputDays: [SleepDay]
    /// What the model was actually given: estimates applied and missing nights filled. A check-in
    /// samples this same input, so the saved prediction is the curve the person was shown.
    public var input: AlertnessInput
    /// The whole input history can contain assumptions even when the latest
    /// sample has regained normal confidence after a recorded night.
    public var filledNightCount: Int { inputDays.count { !$0.hasNightData } }
    public var sleepNeedHours: Double
    public var schedule: HabitualSchedule
    /// The rated type behind this curve, or nil when the phase follows the sleep midpoint.
    public var circadianType: IngreCircadianType?
    /// Low if any part of the waking day rests on assumed sleep or the default schedule.
    public var confidence: Confidence
}

/// Runs a model over a sleep history to forecast one day.
public struct EnergyForecaster: Sendable {
    public var model: any AlertnessModel
    public var parameters: ThreeProcessParameters
    public var sleepNeedHours: Double
    public var calendar: Calendar
    /// The user's own answer. It replaces the sleep-midpoint heuristic (SCIENCE.md section 4, "Personalising
    /// phase"). The two are never added together: no source supports that.
    public let circadianType: IngreCircadianType?
    /// Which estimates the forecast rests on (SCIENCE.md 3.2, 3.3). `.off` here keeps every
    /// research tool reproducing the published behaviour; the app passes `.live`.
    public var estimates: SleepEstimates = .off
    /// Time the user allows for falling asleep, already taken off the episodes they are given,
    /// so the efficiency estimate credits it back instead of charging for it twice.
    public var fallAsleepAllowance: TimeInterval = 0
    public var shortTerm: ShortTermEstimates = .off

    public init(model: any AlertnessModel = ThreeProcessModel(), parameters: ThreeProcessParameters = .published,
                sleepNeedHours: Double = DisplayConventions.defaultSleepNeedHours, calendar: Calendar) {
        self.model = model
        self.parameters = parameters
        self.sleepNeedHours = sleepNeedHours
        circadianType = nil
        self.calendar = calendar
    }

    /// The app's model for a user who may have answered the morning or evening question.
    public init(circadianType: IngreCircadianType?, sleepNeedHours: Double = DisplayConventions.defaultSleepNeedHours,
                calendar: Calendar, estimates: SleepEstimates = .off, fallAsleepAllowance: TimeInterval = 0,
                shortTerm: ShortTermEstimates = .off) {
        parameters = circadianType == nil ? .published : .typeAdjusted
        model = ThreeProcessModel(parameters: parameters)
        self.sleepNeedHours = sleepNeedHours
        self.calendar = calendar
        self.circadianType = circadianType
        self.shortTerm = shortTerm
        self.estimates = estimates
        self.fallAsleepAllowance = fallAsleepAllowance
    }

    /// `noSleepDays` are days whose night the user marked "I didn't sleep"; `detectedNoSleepDays` were detected.
    public func forecast(episodes: [SleepEpisode], noSleepDays: Set<Date> = [], detectedNoSleepDays: Set<Date> = [],
                         for day: Date, now: Date? = nil) -> DayForecast {
        let today = calendar.startOfDay(for: day)
        let simulationStart = calendar.startOfDay(offsetBy: -DisplayConventions.warmUpDays, from: today)
        let earliest = episodes.map { calendar.startOfDay(for: $0.end) }.min().map { min($0, simulationStart) }
            ?? simulationStart
        let days = DayAssigner.days(from: episodes, noSleepDays: noSleepDays,
                                   detectedNoSleepDays: detectedNoSleepDays, firstDay: earliest, lastDay: today, calendar: calendar)
        let schedule = HabitualSchedule.from(days: days, through: today, calendar: calendar,
                                             estimates: estimates, fallAsleepAllowance: fallAsleepAllowance)
        let acrophase = circadianType?.phaseHours ?? schedule.acrophaseHours(parameters: parameters)
        let simulated = days.filter { $0.day >= simulationStart }
        var input = SleepHistory.modelInput(days: simulated, schedule: schedule, sleepNeedHours: sleepNeedHours,
                                            acrophaseHours: acrophase, calendar: calendar,
                                            estimates: estimates, fallAsleepAllowance: fallAsleepAllowance)

        input.shortTerm = shortTerm
        let todayRecord = simulated.last!
        let wake = todayRecord.mainSleep.map(\.end).max()
            ?? SleepHistory.habitualNight(on: today, schedule: schedule, sleepNeedHours: sleepNeedHours,
                                          calendar: calendar, estimates: estimates)!.end
        let bedtime = schedule.onset.nextOccurrence(atOrAfter: wake.addingTimeInterval(60), in: calendar)!

        let step = DisplayConventions.sampleInterval
        let curve = model.predict(input, from: wake, to: bedtime, step: step)
        let events = EventDetector.events(waking: curve, bedtime: bedtime, calendar: calendar, parameters: parameters)
        let referencePeak = RestedPeak.referencePeak(model: model, schedule: schedule, sleepNeedHours: sleepNeedHours,
                                                     acrophaseHours: acrophase, endingOn: today, calendar: calendar)

        let todayPeak = curve.filter { !$0.isAsleep }.map(\.alertness).max() ?? parameters.scaleMinimum
        var nowPercent: Double?
        var sleepOnlyNowPercent: Double?
        if let now, now >= wake, now <= bedtime,
           let sample = model.predict(input, from: now, to: now, step: step).first, !sample.isAsleep {
            sleepOnlyNowPercent = RestedPeak.percent(sample.homeostatic + sample.circadian + sample.ultradian,
                                                       referencePeak: referencePeak, parameters: parameters)
            nowPercent = RestedPeak.percent(sample.alertness, referencePeak: referencePeak, parameters: parameters)
        }
        let confidence = min(curve.map(\.confidence).min() ?? .low, schedule.confidence)
        return DayForecast(day: today, wake: wake, bedtime: bedtime, curve: curve, events: events,
                           referencePeak: referencePeak,
                           todayPercent: RestedPeak.percent(todayPeak, referencePeak: referencePeak, parameters: parameters),
                           nowPercent: nowPercent, sleepOnlyNowPercent: sleepOnlyNowPercent, inputDays: simulated, input: input, sleepNeedHours: sleepNeedHours,
                           schedule: schedule, circadianType: circadianType, confidence: confidence)
    }
}

public extension EnergyForecaster {
    /// The day after a night that hasn't happened, for "what if I went to bed then?" (SCIENCE.md section 2.1).
    /// `night` is time in bed and goes through the same estimate as a night the phone detects, so a tried night and the
    /// same night once recorded give the same curve. No new equation: only the input is supposed.
    func forecast(trying night: DateInterval, episodes: [SleepEpisode], noSleepDays: Set<Date> = [],
                  detectedNoSleepDays: Set<Date> = []) -> DayForecast {
        let start = min(night.start.addingTimeInterval(fallAsleepAllowance), night.end.addingTimeInterval(-60))
        let supposed = SleepEpisode(fragments: [DateInterval(start: start, end: night.end)], quality: .estimated, origins: [.motionDetected])
        let known = episodes.filter { $0.end <= night.start }
        return forecast(episodes: known + [supposed], noSleepDays: noSleepDays, detectedNoSleepDays: detectedNoSleepDays, for: night.end)
    }
}

/// "Percent of rested peak": a display **convention**, not a scientific quantity (SCIENCE.md section 6).
public enum RestedPeak {
    /// Peak waking alertness on the last day of a simulation in which the user follows their habitual schedule,
    /// sleeping exactly N hours, for `DisplayConventions.referenceSimulationDays` days ending on `endingOn`.
    public static func referencePeak(model: any AlertnessModel, schedule: HabitualSchedule, sleepNeedHours: Double,
                                     acrophaseHours: Double, endingOn day: Date, calendar: Calendar) -> Double {
        let lastDay = calendar.startOfDay(for: day)
        let nights = (0..<DisplayConventions.referenceSimulationDays).compactMap { offset -> DateInterval? in
            let night = calendar.date(byAdding: .day, value: -offset, to: lastDay)!
            // `.off`, deliberately: rested means sleeping the target, not sleeping what they
            // usually do, so no estimate belongs in the reference (SCIENCE.md 3.3).
            return SleepHistory.habitualNight(on: night, schedule: schedule, sleepNeedHours: sleepNeedHours,
                                              calendar: calendar, estimates: .off)
        }
        let input = AlertnessInput(sleep: nights, sleepNeedHours: sleepNeedHours, acrophaseHours: acrophaseHours,
                                   calendar: calendar)
        let wake = nights[0].end
        let nextOnset = wake.addingTimeInterval((24 - sleepNeedHours) * 3600)
        return model.predict(input, from: wake, to: nextOnset, step: DisplayConventions.sampleInterval)
            .map(\.alertness).max() ?? 0
    }

    /// clamp((A − 1) / (A_ref − 1), 0, 1.05), where 1 is the bottom of the model's scale.
    public static func percent(_ alertness: Double, referencePeak: Double,
                               parameters: ThreeProcessParameters = .published) -> Double {
        let floor = parameters.scaleMinimum
        guard referencePeak > floor else { return 0 }
        return min(max((alertness - floor) / (referencePeak - floor), 0), DisplayConventions.percentCeiling)
    }
}
