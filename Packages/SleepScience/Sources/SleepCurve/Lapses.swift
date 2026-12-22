import Foundation
import SleepScience

/// The app's forecast beside McCauley et al. (2013) on the same invented nights. The two scales have no published
/// conversion, so compare the times and the direction of change, never the numbers.
@MainActor func printLapseReport(day: Date, calendar: Calendar) {
    let forecaster = EnergyForecaster(sleepNeedHours: 8, calendar: calendar)
    let model = McCauleyModel()
    func number(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
    func lapses(_ sleep: [DateInterval], from start: Date, to end: Date) -> [LapseSample] {
        // Every preset opens with eight hours from 23:00, so the routine before it ends 16 hours earlier.
        let baseline = McCauleyModel.Baseline(lastWake: sleep[0].start.addingTimeInterval(-16 * 3600), hoursInBed: 8)
        return model.predict(sleep: sleep, baseline: baseline, calendar: calendar, from: start, to: end,
                             step: DisplayConventions.sampleInterval)
    }

    print("# Synthetic histories, 2026-04-21 America/New_York, 8 h need, 5 min grid")
    print("# lapses: McCauley 2013, expected on a 10-minute reaction test, more is worse. turns: where the curve changes direction")
    print("preset,window_start,window_end,app_peak,app_peak_A,app_A_at_end,lapses_at_wake,turns,lapses_at_end")
    for name in ["regular", "short", "deprived", "shifted"] {
        let episodes = EpisodeMerger.episodes(from: presetSamples(name, target: day, calendar: calendar))
        let forecast = forecaster.forecast(episodes: episodes, noSleepDays: name == "deprived" ? [day] : [], for: day)
        let app = forecast.curve.filter { !$0.isAsleep }
        let peak = app.max { $0.alertness < $1.alertness }!
        let curve = lapses(episodes.flatMap(\.fragments), from: forecast.wake, to: forecast.bedtime)
        let turns = zip(curve.indices, curve).dropFirst().dropLast().filter { index, sample in
            (sample.lapses - curve[index - 1].lapses) * (curve[index + 1].lapses - sample.lapses) < 0
        }.map { index, sample in
            (sample.lapses > curve[index - 1].lapses ? "worst " : "best ")
                + "\(ClockTime(of: sample.time, in: calendar)) \(number(sample.lapses))"
        }
        print([name, "\(ClockTime(of: forecast.wake, in: calendar))", "\(ClockTime(of: forecast.bedtime, in: calendar))",
               "\(ClockTime(of: peak.time, in: calendar))", number(peak.alertness), number(app.last!.alertness),
               number(curve[0].lapses), turns.joined(separator: " / "), number(curve.last!.lapses)].joined(separator: ","))
    }

    print("\n# Noon after each night of the short preset: night 0 is the last of eight hours, then 14 nights of six")
    print("night,app_A,lapses")
    let episodes = EpisodeMerger.episodes(from: presetSamples("short", target: day, calendar: calendar))
    let sleep = episodes.flatMap(\.fragments)
    let input = AlertnessInput(sleep: sleep, sleepNeedHours: 8,
                               acrophaseHours: ThreeProcessParameters.published.defaultAcrophaseHours, calendar: calendar)
    for night in 0...14 {
        let noon = ClockTime(hour: 12, minute: 0).on(day: calendar.date(byAdding: .day, value: night - 14, to: day)!, in: calendar)!
        let alertness = ThreeProcessModel().predict(input, from: noon, to: noon, step: 60)[0].alertness
        print("\(night),\(number(alertness)),\(number(lapses(sleep, from: noon, to: noon)[0].lapses))")
    }
}
