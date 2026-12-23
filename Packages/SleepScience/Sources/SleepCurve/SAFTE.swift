import Foundation
import SleepScience

/// The original SAFTE model (Hursh et al. 2004) on the same invented histories. Output is predicted
/// cognitive effectiveness as a percentage of a rested baseline: more is better, and unlike the
/// other two research models the level is the paper's own published unit.
///
/// This is the only model in the package whose own equations produce a morning peak, an afternoon
/// dip and an evening peak, which is why it is here. Three gaps in the printed equations are filled
/// by labelled best estimates (SCIENCE.md sections 1.1 and 4.1.1); the last section of the report
/// measures what the first of them is worth.
///
/// `Verification/check_safte_model.py` recomputes every number here from the published equations
/// alone. Nothing here reaches the app.
@MainActor func printSAFTEReport(day: Date, calendar: Calendar) {
    let model = SAFTEModel()
    let literal = SAFTEModel(estimates: .literal)
    func number(_ value: Double) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
    func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
    func history(_ name: String) -> (sleep: [DateInterval], forecast: DayForecast) {
        let episodes = EpisodeMerger.episodes(from: presetSamples(name, target: day, calendar: calendar))
        let forecaster = EnergyForecaster(sleepNeedHours: 8, calendar: calendar)
        let forecast = forecaster.forecast(episodes: episodes,
                                           noSleepDays: name == "deprived" ? [day] : [], for: day)
        return (episodes.flatMap(\.fragments), forecast)
    }

    print("# SAFTE, Hursh et al. 2004, original fixed-capacity equations. Synthetic histories, 2026-04-21 America/New_York")
    print("# effectiveness in percent of a rested baseline: more is better. Reservoir in percent of 2880 units")
    print("preset,wake,bedtime,at_wake,at_bedtime,best_time,best,worst_time,worst,reservoir_at_wake")
    for name in ["regular", "short", "deprived", "shifted"] {
        let (sleep, forecast) = history(name)
        let input = AlertnessInput(sleep: sleep, sleepNeedHours: 8, acrophaseHours: 16.8, calendar: calendar)
        let curve = model.predict(input, from: forecast.wake, to: forecast.bedtime,
                                  step: DisplayConventions.sampleInterval)
        guard let first = curve.first, let last = curve.last,
              let best = curve.max(by: { $0.alertness < $1.alertness }),
              let worst = curve.min(by: { $0.alertness < $1.alertness }) else { continue }
        print([name, clock(forecast.wake), clock(forecast.bedtime), number(first.alertness),
               number(last.alertness), clock(best.time), number(best.alertness),
               clock(worst.time), number(worst.alertness), number(first.homeostatic)]
            .joined(separator: ","))
    }

    print("")
    print("# Turning points of the waking day, after the two-hour inertia window, on a one-minute grid.")
    print("# This is the zone set the three-process model and the unified model do not produce")
    print("preset,kind,time,effectiveness")
    for name in ["regular", "short"] {
        let (sleep, forecast) = history(name)
        let input = AlertnessInput(sleep: sleep, sleepNeedHours: 8, acrophaseHours: 16.8, calendar: calendar)
        let curve = model.predict(input, from: forecast.wake.addingTimeInterval(120 * 60),
                                  to: forecast.bedtime, step: 60)
        for index in 1..<max(curve.count - 1, 1) {
            let before = curve[index - 1].alertness, here = curve[index].alertness, after = curve[index + 1].alertness
            if here > before && here > after {
                print([name, "max", clock(curve[index].time), number(here)].joined(separator: ","))
            }
            if here < before && here < after {
                print([name, "min", clock(curve[index].time), number(here)].joined(separator: ","))
            }
        }
    }

    print("")
    print("# Noon on each night of the short preset: night 0 is the last of eight hours, then 14 of six.")
    print("# Unlike McCauley 2013 and the unified model, this one settles within days rather than weeks")
    print("night,effectiveness,change")
    let (shortSleep, shortForecast) = history("short")
    let shortInput = AlertnessInput(sleep: shortSleep, sleepNeedHours: 8, acrophaseHours: 16.8, calendar: calendar)
    var previous: Double?
    for night in 0...14 {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0,
                                 of: shortForecast.wake.addingTimeInterval(Double(night - 14) * 24 * 3600))!
        guard let sample = model.predict(shortInput, from: noon, to: noon, step: 300).first else { continue }
        let change = previous.map { number(sample.alertness - $0) } ?? "-"
        print([String(night), number(sample.alertness), change].joined(separator: ","))
        previous = sample.alertness
    }

    print("")
    print("# What the bounded-restoration estimate is worth against the printed equations (SCIENCE.md 4.1.1,")
    print("# gap 1). literal_min_reservoir below zero or above 100 is the printed form leaving the reservoir")
    print("preset,max_difference,estimate_min_reservoir,literal_min_reservoir,literal_max_reservoir")
    for name in ["regular", "short", "deprived", "shifted"] {
        let (sleep, forecast) = history(name)
        let input = AlertnessInput(sleep: sleep, sleepNeedHours: 8, acrophaseHours: 16.8, calendar: calendar)
        let from = forecast.wake.addingTimeInterval(-24 * 3600)
        let bounded = model.predict(input, from: from, to: forecast.bedtime, step: 300)
        let printed = literal.predict(input, from: from, to: forecast.bedtime, step: 300)
        guard bounded.count == printed.count else {
            // With every estimate off the model declines a drifting history (SCIENCE.md 4.1.1,
            // gap 3), so there is nothing to compare against on this preset.
            print([name, "no comparison: the printed equations give no phase rule", "-", "-", "-"]
                .joined(separator: ","))
            continue
        }
        var difference = 0.0
        for (a, b) in zip(bounded, printed) { difference = max(difference, abs(a.alertness - b.alertness)) }
        print([name, number(difference), number(bounded.map { $0.homeostatic }.min() ?? 0),
               number(printed.map { $0.homeostatic }.min() ?? 0),
               number(printed.map { $0.homeostatic }.max() ?? 0)]
            .joined(separator: ","))
    }
}
