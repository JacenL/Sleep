import Foundation
import SleepScience

/// Controlled examples, not draws from a distribution of phone behaviour.
/// The same trace can represent more than one independently stated time in bed.
private enum Scenario: String, CaseIterable {
    case ordinary, interruption, lateBed, eveningDesk, morningDesk, shortNight, moving, allNighter, unknown

    func outcomes(on day: Date, calendar: Calendar) -> [NightDetection] {
        let previous = calendar.date(byAdding: .day, value: -1, to: day)!
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            ClockTime(hour: hour, minute: minute).on(day: hour >= 18 ? previous : day, in: calendar)!
        }
        let reference = DateInterval(start: at(23), end: at(7))
        var diary = NightDetection.night(reference)
        var still = [reference]
        var steps: [StepSlice] = []
        switch self {
        case .ordinary: break
        case .interruption, .lateBed:
            // Identical steps. The first still block could be sleep or a phone on a desk.
            steps = [at(2, 50), at(2, 55), at(3)].map {
                StepSlice(interval: DateInterval(start: $0, duration: 300), steps: 1)
            }
            if self == .lateBed { diary = .night(DateInterval(start: at(3, 5), end: at(7))) }
        case .eveningDesk:
            still.insert(DateInterval(start: at(20, 45), end: at(22, 40)), at: 0)
        case .morningDesk:
            still.append(DateInterval(start: at(7, 25), end: at(9)))
        case .shortNight:
            diary = .night(DateInterval(start: at(5), end: at(7)))
            still = [DateInterval(start: at(5), end: at(5, 50)), DateInterval(start: at(6, 5), end: at(7))]
        case .moving, .allNighter, .unknown:
            still = []
            if self == .allNighter { diary = .noSleep(provisional: false) }
        }
        var activity = [MotionRecord(start: at(18), state: self == .unknown ? .unknown : .moving)]
        for span in still {
            activity.append(MotionRecord(start: span.start, state: .still))
            activity.append(MotionRecord(start: span.end, state: .moving))
        }
        let replay = NightDetector.replay(nightEndingOn: day, activity: activity, steps: steps,
                                          now: at(14), calendar: calendar)!
        return [diary, replay.standard, replay.longerGap]
    }
}

func printInterruptionReport() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/New_York")!
    let day = calendar.date(from: DateComponents(year: 2026, month: 5, day: 2))!
    let model = EnergyForecaster(sleepNeedHours: 8, calendar: calendar)
    func local(_ time: Date) -> String { ClockTime(of: time, in: calendar).description }
    print("# Synthetic histories ending 2026-05-02, America/New_York. Eight-hour target, no allowance.")
    print("scenario,repeats,source,bed,rise,zero_nights,missing_nights,debt_min,usual_bed,usual_wake,peak_pct,peak_time")
    for scenario in Scenario.allCases {
        for repeats in [1, 7, 14] {
            let days = (0...DisplayConventions.warmUpDays).reversed().map { offset in
                let date = calendar.date(byAdding: .day, value: -offset, to: day)!
                let kind = offset < repeats ? scenario : .ordinary
                return (date, kind.outcomes(on: date, calendar: calendar))
            }
            for (index, source) in ["diary", "under15", "under60"].enumerated() {
                var samples: [SleepSample] = []
                var zeros = Set<Date>()
                var bed = "", rise = ""
                for (date, results) in days {
                    switch results[index] {
                    case .night(let interval):
                        samples.append(SleepSample(interval: interval, kind: index == 0 ? .asleep : .inBed,
                                                   source: "synthetic", origin: index == 0 ? .typed : .motionDetected))
                        if date == day { bed = local(interval.start); rise = local(interval.end) }
                    case .noSleep: zeros.insert(date)
                    case .undecided: break
                    }
                }
                let forecast = model.forecast(episodes: EpisodeMerger.episodes(from: samples),
                                              noSleepDays: index == 0 ? zeros : [],
                                              detectedNoSleepDays: index == 0 ? [] : zeros, for: day)
                let ledger = DebtLedger.compute(days: forecast.inputDays, today: day, sleepNeedHours: 8, calendar: calendar)
                var row = [scenario.rawValue, String(repeats), source, bed, rise,
                           String(zeros.count), String(ledger.daysWithoutData)]
                // Match the dashboard's empty state. A filled reference is not observed sleep.
                if ledger.daysWithoutData == ledger.entries.count {
                    row += Array(repeating: "", count: 5)
                } else {
                    let peak = forecast.curve.filter { !$0.isAsleep }.max { $0.alertness < $1.alertness }!
                    row += [String(Int((ledger.balanceHours * 60).rounded())),
                            forecast.schedule.onset.description, forecast.schedule.wake.description,
                            String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), forecast.todayPercent * 100),
                            local(peak.time)]
                }
                print(row.joined(separator: ","))
            }
        }
    }
}
