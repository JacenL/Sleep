import Foundation
import SleepScience

/// The unified model of performance (Ramakrishnan et al. 2016) on the same invented histories, with and
/// without caffeine. Output is expected lapses on a 10-minute reaction test: more is worse, and the level
/// is only a comparison within one run (the papers add a per-study constant before comparing with data).
/// `Verification/check_ump.py` recomputes every number here from the published equations alone.
@MainActor func printUnifiedReport(day: Date, calendar: Calendar) {
    let model = UnifiedPerformanceModel()
    func number(_ value: Double) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
    func baseline(_ sleep: [DateInterval]) -> UnifiedPerformanceModel.Baseline {
        // Every preset opens with eight hours from 23:00, so the routine before it ends 16 hours earlier.
        .init(lastWake: sleep[0].start.addingTimeInterval(-16 * 3600), hoursInBed: 8)
    }

    print("# Unified model of performance, Ramakrishnan et al. 2016. Synthetic histories, 2026-04-21 America/New_York, 5 min grid")
    print("# lapses on a 10-minute reaction test, group average. Absolute level is not interpretable: compare within a column")
    print("preset,wake,bedtime,lapses_at_wake,lapses_at_bedtime,best_time,best,worst_time,worst,debt_at_wake")
    for name in ["regular", "short", "deprived", "shifted"] {
        let episodes = EpisodeMerger.episodes(from: presetSamples(name, target: day, calendar: calendar))
        let sleep = episodes.flatMap(\.fragments)
        let forecaster = EnergyForecaster(sleepNeedHours: 8, calendar: calendar)
        let forecast = forecaster.forecast(episodes: episodes, noSleepDays: name == "deprived" ? [day] : [], for: day)
        let curve = model.predict(sleep: sleep, baseline: baseline(sleep), from: forecast.wake,
                                  to: forecast.bedtime, step: DisplayConventions.sampleInterval,
                                  calendar: calendar)
        let best = curve.min { $0.value < $1.value }!
        let worst = curve.max { $0.value < $1.value }!
        print([name, "\(ClockTime(of: forecast.wake, in: calendar))", "\(ClockTime(of: forecast.bedtime, in: calendar))",
               number(curve[0].value), number(curve.last!.value),
               "\(ClockTime(of: best.time, in: calendar))", number(best.value),
               "\(ClockTime(of: worst.time, in: calendar))", number(worst.value),
               number(curve[0].sleepDebt)].joined(separator: ","))
    }

    print("\n# Noon after each night of the short preset: night 0 is the last of eight hours, then 14 nights of six")
    print("# with_coffee: 200 mg swallowed at 08:00 that morning")
    print("night,lapses,with_coffee,caffeine_factor")
    let episodes = EpisodeMerger.episodes(from: presetSamples("short", target: day, calendar: calendar))
    let sleep = episodes.flatMap(\.fragments)
    for night in 0...14 {
        let date = calendar.date(byAdding: .day, value: night - 14, to: day)!
        let noon = ClockTime(hour: 12, minute: 0).on(day: date, in: calendar)!
        let coffee = CaffeineIntake(time: ClockTime(hour: 8, minute: 0).on(day: date, in: calendar)!,
                                    milligrams: 200)
        let plain = model.predict(sleep: sleep, baseline: baseline(sleep), from: noon, to: noon,
                                  step: 300, calendar: calendar)[0]
        let withCoffee = model.predict(sleep: sleep, caffeine: [coffee], baseline: baseline(sleep),
                                       from: noon, to: noon, step: 300, calendar: calendar)[0]
        print("\(night),\(number(plain.value)),\(number(withCoffee.value)),\(number(withCoffee.caffeineFactor))")
    }

    print("\n# Caffeine factor gPD by dose and hours since a swallowed dose (equations 6a, 6b)")
    print("hours,100mg,200mg,400mg,600mg")
    let taken = ClockTime(hour: 8, minute: 0).on(day: day, in: calendar)!
    for step in 0...16 {
        let hours = Double(step) / 2
        let factors = [100.0, 200, 400, 600].map { dose in
            number(model.caffeineFactor(at: taken.addingTimeInterval(hours * 3600),
                                        doses: [CaffeineIntake(time: taken, milligrams: dose)]))
        }
        print(([number(hours)] + factors).joined(separator: ","))
    }
}
