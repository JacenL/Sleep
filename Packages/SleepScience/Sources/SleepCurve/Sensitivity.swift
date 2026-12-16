import Foundation
import SleepScience

/// Reproducible sensitivity analysis using the same calculation path as the dashboard.
/// These are hypothetical inputs, not observed errors or a model validation set.
func printSensitivityReport() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let today = calendar.date(from: DateComponents(year: 2026, month: 4, day: 21))!
    let need = 8.0
    let model = EnergyForecaster(sleepNeedHours: need, calendar: calendar)
    print("# Synthetic nights ending at 07:00, America/New_York, 2026-04-21, 8 h target")
    print("scenario,recorded_nights,missing_nights,debt_hours,predicted_peak_percent,peak_local_time")
    func report(_ name: String, minutes: Int, missing: Bool = false, automaticZero: Bool = false) {
        let samples: [SleepSample] = (0...DisplayConventions.warmUpDays).compactMap { offset in
            if offset == 0 && (missing || automaticZero) { return nil }
            let day = calendar.date(byAdding: .day, value: -offset, to: today)!
            let wake = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
            let start = calendar.date(byAdding: .minute, value: -minutes, to: wake)!
            return SleepSample(start: start, end: wake, kind: .inBed, source: "synthetic", origin: .motionDetected)
        }
        let forecast = model.forecast(episodes: EpisodeMerger.episodes(from: samples),
                                      detectedNoSleepDays: automaticZero ? [today] : [], for: today)
        let ledger = DebtLedger.compute(days: forecast.inputDays, today: today, sleepNeedHours: need, calendar: calendar)
        let peak = forecast.curve.filter { !$0.isAsleep }.max { $0.alertness < $1.alertness }!
        let time = ClockTime(of: peak.time, in: calendar)
        let percentage = String(format: "%.2f", forecast.todayPercent * 100)
        print("\(name),\(ledger.entries.count - ledger.daysWithoutData),\(ledger.daysWithoutData),\(ledger.balanceHours),\(percentage),\(time)")
    }
    report("seven_hours", minutes: 420)
    report("start_30_min_early", minutes: 450)
    report("start_30_min_late", minutes: 390)
    report("eight_hours", minutes: 480)
    report("last_night_missing", minutes: 480, missing: true)
    report("last_night_false_zero", minutes: 480, automaticZero: true)
}
