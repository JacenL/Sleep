import Foundation

/// When to ask someone how alert they feel, so that their answers are worth the asking.
///
/// A rating is only informative where the things we are unsure about disagree. The app sets the
/// body clock from a rated morning-or-evening answer when there is one, and from recorded
/// mid-sleep when there is not, and for a late sleeper those two put the daily peak hours apart
/// (docs/SCIENCE.md 7.1). So the prompts go where the two candidate curves differ most, subject
/// to being awake, spaced out, and not in the hour after waking, where grogginess the model does
/// not include would swamp the difference.
///
/// With nothing to tell apart — no rated answer, so only one candidate — the prompts spread
/// evenly across the waking day instead, which is the best that can be done for a general record.
public enum CheckInPlan {
    /// One way the body clock might be set, with the model variant that belongs to it.
    public struct Candidate: Sendable, Equatable {
        public let parameters: ThreeProcessParameters
        public let acrophaseHours: Double

        public init(parameters: ThreeProcessParameters, acrophaseHours: Double) {
            self.parameters = parameters
            self.acrophaseHours = acrophaseHours
        }
    }

    /// The hour after waking is left out: sleep inertia is real, the v1 curve does not model it,
    /// and a rating there would say more about grogginess than about the body clock.
    public static let settleAfterWake: TimeInterval = 3600
    /// Nothing within this of habitual sleep onset, so the last prompt is not a bedtime nag.
    public static let stopBeforeBed: TimeInterval = 3600
    /// Ratings closer together than this say nearly the same thing.
    public static let minimumGap: TimeInterval = 3 * 3600
    /// What a day's prompts cost in attention. More than this is nagging, and the owner said
    /// plainly that they will miss some.
    public static let maximumPerDay = 4

    /// Prompt times inside one waking day, most informative first by construction but returned
    /// in time order. `count` is clamped to `maximumPerDay`.
    public static func times(waking: DateInterval, candidates: [Candidate], sleep: [DateInterval],
                             sleepNeedHours: Double, count: Int, calendar: Calendar,
                             step: TimeInterval = 15 * 60) -> [Date] {
        let wanted = min(max(count, 0), maximumPerDay)
        guard wanted > 0 else { return [] }
        let from = waking.start.addingTimeInterval(settleAfterWake)
        let to = waking.end.addingTimeInterval(-stopBeforeBed)
        guard to > from else { return [] }

        // How much the candidates disagree at each moment. With one candidate they never do, and
        // evenly spaced times are the fallback.
        let predictions = candidates.map { candidate -> [AlertnessSample] in
            let model = ThreeProcessModel(parameters: candidate.parameters)
            let input = AlertnessInput(sleep: sleep, sleepNeedHours: sleepNeedHours,
                                       acrophaseHours: candidate.acrophaseHours, calendar: calendar)
            return model.predict(input, from: from, to: to, step: step)
        }
        guard let reference = predictions.first, !reference.isEmpty else { return [] }
        // Asleep samples are not moments to ask at, whatever the candidates say.
        let slots = reference.filter { !$0.isAsleep }.map(\.time)
        guard !slots.isEmpty else { return [] }
        guard predictions.count > 1 else { return evenlySpaced(slots: slots, count: wanted) }
        let curves = predictions.map { samples in
            Dictionary(samples.map { ($0.time, $0.alertness) }, uniquingKeysWith: { first, _ in first })
        }
        let spread = slots.map { time -> Double in
            let values = curves.compactMap { $0[time] }
            guard values.count == curves.count else { return 0 }
            return (values.max() ?? 0) - (values.min() ?? 0)
        }

        // Greedy: take the sharpest disagreement, then the next that is far enough away from
        // every time already taken. Greedy is enough here, and it is easy to explain.
        var chosen: [Date] = []
        for index in spread.indices.sorted(by: { spread[$0] > spread[$1] }) {
            guard chosen.count < wanted else { break }
            let time = slots[index]
            guard chosen.allSatisfy({ abs($0.timeIntervalSince(time)) >= minimumGap }) else { continue }
            chosen.append(time)
        }
        return chosen.sorted()
    }

    private static func evenlySpaced(slots: [Date], count: Int) -> [Date] {
        guard let first = slots.first, let last = slots.last else { return [] }
        guard count > 1 else { return [slots[slots.count / 2]] }
        let span = last.timeIntervalSince(first)
        return (0..<count).map { first.addingTimeInterval(span * Double($0) / Double(count - 1)) }
            .map { target in slots.min { abs($0.timeIntervalSince(target)) < abs($1.timeIntervalSince(target)) }! }
    }

    /// The two ways this app might set someone's body clock. One candidate means there is nothing
    /// to tell apart: the rated answer is absent, so recorded mid-sleep is already what is used.
    public static func candidates(circadianType: IngreCircadianType?, schedule: HabitualSchedule) -> [Candidate] {
        let observed = Candidate(parameters: .published,
                                 acrophaseHours: schedule.acrophaseHours(parameters: .published))
        guard let circadianType else { return [observed] }
        return [Candidate(parameters: .typeAdjusted, acrophaseHours: circadianType.phaseHours), observed]
    }

    /// Prompt times over the reminder horizon, skipping any that have passed, fall in quiet
    /// hours, or land in recorded or planned sleep. Mirrors `SleepReminder.upcoming`.
    public static func upcoming(days: [SleepDay], plan: SleepPlan, preferences: SleepPlan.Preferences,
                                perDay: Int, quietHours: ReminderPreferences.QuietHours?,
                                circadianType: IngreCircadianType?, now: Date, calendar: Calendar,
                                estimates: SleepEstimates = .off,
                                fallAsleepAllowance: TimeInterval = 0) -> [Date] {
        guard perDay > 0 else { return [] }
        let today = calendar.startOfDay(for: now)
        let end = now.addingTimeInterval(DisplayConventions.reminderHorizon)
        let schedule = HabitualSchedule.from(days: days, through: today, calendar: calendar)
        let candidates = candidates(circadianType: circadianType, schedule: schedule)
        let forecaster = EnergyForecaster(circadianType: circadianType, sleepNeedHours: plan.targetHours,
                                          calendar: calendar, estimates: estimates,
                                          fallAsleepAllowance: fallAsleepAllowance)
        let episodes = days.flatMap(\.episodes)
        let explicit = Set(days.filter { $0.noSleepMarked && !$0.noSleepDetected }.map(\.day))
        let detected = Set(days.filter(\.noSleepDetected).map(\.day))
        let nights = plan.week(preferences)
        let known = days.flatMap { $0.episodes.flatMap(\.fragments) }

        var result: [Date] = []
        var day = today
        while day <= end {
            let forecast = forecaster.forecast(episodes: episodes, noSleepDays: explicit,
                                               detectedNoSleepDays: detected, for: day)
            let waking = DateInterval(start: forecast.wake, end: max(forecast.bedtime, forecast.wake))
            for time in times(waking: waking, candidates: candidates, sleep: episodes.flatMap(\.fragments),
                              sleepNeedHours: plan.targetHours, count: perDay, calendar: calendar) {
                guard time > now, time <= end else { continue }
                guard quietHours?.contains(ClockTime(of: time, in: calendar)) != true else { continue }
                guard !nights.contains(where: { time >= $0.bed && time < $0.wake }) else { continue }
                guard !known.contains(where: { time >= $0.start && time < $0.end }) else { continue }
                result.append(time)
            }
            day = calendar.startOfDay(offsetBy: 1, from: day)
        }
        return Array(Set(result)).sorted()
    }
}
