import Foundation
import SleepScience

private extension ForecastVariant {
    var label: String {
        switch self {
        case .app: "app"
        case .fixed5c: "5c"
        case .withUltradian6c(let type): "6c_\(type.rawValue)"
        case .withoutUltradian6d(let type): "6d_\(type.rawValue)"
        }
    }
}

/// Use the dashboard's exact warm-up and wake window, including an explicit
/// all-nighter. Compare times, never transfer a score threshold across variants.
@MainActor func printVariantReport(day: Date, calendar: Calendar) {
    let forecaster = EnergyForecaster(sleepNeedHours: 8, calendar: calendar)
    func local(_ date: Date) -> String {
        let suffix = calendar.isDate(date, inSameDayAs: day) ? "" : "+1"
        return "\(ClockTime(of: date, in: calendar))\(suffix)"
    }
    func decimal(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    print("# Synthetic histories, 2026-04-21 America/New_York, 8 h need, 5 min grid, +1 means next day")
    print("preset,variant,phase_hours,window_start,window_end,peak_local,minutes_from_app_peak,morning_peak,dip,evening_peak")
    for name in ["regular", "short", "deprived", "shifted"] {
        let episodes = EpisodeMerger.episodes(from: presetSamples(name, target: day, calendar: calendar))
        let forecast = forecaster.forecast(episodes: episodes, noSleepDays: name == "deprived" ? [day] : [], for: day)
        let input = SleepHistory.modelInput(days: forecast.inputDays, schedule: forecast.schedule,
                                            sleepNeedHours: forecast.sleepNeedHours,
                                            acrophaseHours: forecast.schedule.acrophaseHours(), calendar: calendar)
        let appPeak = forecast.curve.filter { !$0.isAsleep }.max { $0.alertness < $1.alertness }!
        for variant in ForecastVariant.scenarios {
            let curve = variant.predict(input, from: forecast.wake, to: forecast.bedtime,
                                        step: DisplayConventions.sampleInterval)
            let awake = curve.filter { !$0.isAsleep }
            let peak = awake.max { $0.alertness < $1.alertness }!
            let delta = Int(peak.time.timeIntervalSince(appPeak.time) / 60)
            let events = EventDetector.conditionalPeaks(awake, calendar: calendar)
            func time(_ kind: EnergyEvent.Kind) -> String {
                events.first { $0.kind == kind }.map { local($0.time) } ?? ""
            }
            print([name, variant.label, decimal(variant.phaseHours(for: input)), local(forecast.wake),
                   local(forecast.bedtime), local(peak.time), String(delta), time(.morningPeak),
                   time(.afternoonDip), time(.eveningPeak)].joined(separator: ","))
        }
    }
}
