import Foundation
import Testing
@testable import SleepScience

/// McCauley et al. (2013) against the paper's own predictions. The study schedules run on a fixed clock, up at 07:30
/// after 8 hours in bed. Figures were read from the PDF, see RESEARCH.md, "McCauley 2013".
@Suite struct McCauleyModelTests {
    let clock = TestClock(timeZone: "UTC")
    let model = McCauleyModel()
    var baseline: McCauleyModel.Baseline { .init(lastWake: start, hoursInBed: 8) }

    /// Scheduled waking on day 0, the last baseline day.
    var start: Date { clock.date(2031, 5, 1, 7, 30) }

    /// Time in bed ending at 07:30, `hours[0]` on the first night after `start`.
    func nights(_ hours: [Double], upAt offset: Double = 0) -> [DateInterval] {
        hours.enumerated().filter { $0.element > 0 }.map { index, length in
            let end = start.addingTimeInterval(.hours(Double(index + 1) * 24 + offset))
            return DateInterval(start: end.addingTimeInterval(-.hours(length)), end: end)
        }
    }

    func lapses(_ sleep: [DateInterval], at hours: [Double]) -> [Double] {
        hours.map { hour in
            let time = start.addingTimeInterval(.hours(hour))
            return model.predict(sleep: sleep, baseline: baseline, calendar: clock.calendar, from: time, to: time, step: 60)[0].lapses
        }
    }

    /// The printed parameters are rounded, which moves these schedules by up to 6%. See the rounding check in
    /// check_mccauley.py, where one set inside the rounding matches every reading within 0.2 lapses.
    func expect(_ values: [Double], near readings: [Double], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(values.count == readings.count, sourceLocation: sourceLocation)
        for (value, reading) in zip(values, readings) {
            #expect(abs(value - reading) <= 0.06 * reading, "\(value) against \(reading)", sourceLocation: sourceLocation)
        }
    }

    @Test func threeDaysAwakeMatchFigure1() {
        let tests = stride(from: 4.0, to: 88, by: 2).map { $0 }
        let values = lapses([], at: tests)
        let peaks = (1...3).map { day in
            zip(tests, values).filter { Int((7.5 + $0.0) / 24) == day }.map(\.1).max()!
        }
        expect(peaks, near: [17.1, 23.4, 27.9])
    }

    @Test func shortNightsAndRecoveryMatchFigure1() {
        // Bedtimes on nights 1, 7 and 14, then after one recovery night.
        let four = nights(Array(repeating: 4, count: 14) + [8, 8])
        expect(lapses(four, at: [20, 164, 332, 376]), near: [11.6, 17.0, 22.8, 16.4])
        let six = nights(Array(repeating: 6, count: 14) + [8, 8])
        expect(lapses(six, at: [18, 162, 330, 376]), near: [8.7, 10.4, 11.7, 9.0])
        let eight = nights(Array(repeating: 8, count: 16))
        expect(lapses(eight, at: [16, 160, 328, 376]), near: [6.15, 6.15, 6.15, 6.15])
    }

    /// The same four hours by day instead of at night, from the first bar at 15:30 on day 1.
    @Test func daytimeSleepMatchesFigure6() {
        let days = (0..<8).map { day in
            DateInterval(start: start.addingTimeInterval(.hours(32 + Double(day) * 24)), duration: .hours(4))
        }
        let samples = model.predict(sleep: days, baseline: baseline, calendar: clock.calendar,
                                    from: start, to: start.addingTimeInterval(.hours(200)), step: .minutes(5))
        let peaks = [1, 4, 7].map { day in
            samples.filter { !$0.isAsleep && $0.time > start.addingTimeInterval(.hours(Double(day) * 24 - 12))
                && $0.time <= start.addingTimeInterval(.hours(Double(day) * 24 + 8)) }.map(\.lapses).max()!
        }
        expect(peaks, near: [17.0, 18.6, 21.2])
    }

    /// check_mccauley.py solves the same equations separately.
    @Test func matchesTheIndependentCalculation() {
        let state = model.steadyState(hoursInBed: 8, wake: 7.5)
        #expect(abs(state.lapses - 3.907848) < 1e-5)
        #expect(abs(state.modulation - 39.287248) < 1e-5)
        #expect(abs(state.amplitude - 0.021206) < 1e-6)
    }

    @Test func aBaselineDayRepeats() {
        let values = lapses(nights(Array(repeating: 8, count: 30)), at: [6, 30, 726])
        #expect(abs(values[0] - values[1]) < 1e-6)
        #expect(abs(values[0] - values[2]) < 1e-6)
    }

    /// p.1987: up to 20.2 hours awake a day the deficit settles, and beyond that it escalates.
    @Test func escalatesOnlyBeyondTheCriticalWakeTime() {
        func growth(_ hoursInBed: Double) -> Double {
            let values = lapses(nights(Array(repeating: hoursInBed, count: 90)), at: [29, 59, 89].map { $0 * 24 + 6 })
            return (values[2] - values[1]) / (values[1] - values[0])
        }
        #expect(growth(4.5) < 1)
        #expect(growth(3.5) > 1)
    }

    /// Supplement section 2: lapses tend to zero for endless sleep.
    @Test func endlessSleepEndsAtZero() {
        let asleep = model.advance(model.steadyState(hoursInBed: 8, wake: 7.5), hours: 2000, awake: false) { 23.5 + $0 }
        #expect(abs(asleep.lapses) < 1e-6)
    }

    @Test func samplingDoesNotChangeTheCurve() {
        let sleep = nights([4, 4, 0, 6.5])
        func curve(_ step: TimeInterval) -> [Date: Double] {
            Dictionary(uniqueKeysWithValues: model.predict(sleep: sleep, baseline: baseline, calendar: clock.calendar, from: start,
                                                           to: start.addingTimeInterval(.hours(110)), step: step).map { ($0.time, $0.lapses) })
        }
        let fine = curve(.minutes(1)), coarse = curve(.minutes(30))
        for (time, value) in coarse { #expect(abs(value - fine[time]!) < 1e-6) }
        // Starting later doesn't change what came before it.
        let late = lapses(sleep, at: [100])[0]
        #expect(abs(late - fine[start.addingTimeInterval(.hours(100))]!) < 1e-6)
    }

    /// The published model is slow. Two weeks of history don't replace the routine assumed before it.
    @Test func whatCameBeforeTheHistoryStillMatters() {
        let sleep = nights(Array(repeating: 6, count: 14))
        let noon = start.addingTimeInterval(.hours(14 * 24 + 5))
        func value(_ hoursInBed: Double) -> Double {
            model.predict(sleep: sleep, baseline: .init(lastWake: start, hoursInBed: hoursInBed),
                          calendar: clock.calendar, from: noon, to: noon, step: 60)[0].lapses
        }
        #expect(value(6) - value(8) > 1)
    }
}
