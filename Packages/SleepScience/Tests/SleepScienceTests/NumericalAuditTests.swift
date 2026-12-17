import Foundation
import Testing
@testable import SleepScience

/// Independent numerical integration of Ingre et al. (2014), equations 1.1–1.8.
/// This checks implementation and transcription errors. It cannot validate an individual forecast.
struct NumericalAuditTests {
    private let clock = TestClock(timeZone: "UTC")

    // Rather than reuse the production closed forms, integrate dS/dt by fourth-order
    // Runge–Kutta in one-minute steps. The recovery slope is capped at its value at 12.2.
    private func minute(_ s: Double, asleep: Bool, need: Double = 8) -> Double {
        func slope(_ level: Double) -> Double {
            if asleep { return log(6.34 / 0.3) / need * min(14.3 - level, 2.1) }
            return -0.0353 * (level - 2.4)
        }
        let h = 1.0 / 60
        let a = slope(s)
        let b = slope(s + h * a / 2)
        let c = slope(s + h * b / 2)
        let d = slope(s + h * c)
        return s + h * (a + 2 * b + 2 * c + d) / 6
    }

    /// Check all 17 selectable targets. Minutes below are elapsed from local
    /// midnight, with independently specified changes of wall time at 02:00.
    @Test(arguments: 24...40)
    func fragmentedSleepAcrossClockChanges(quarterHours: Int) throws {
        let need = Double(quarterHours) / 4
        let local = TestClock(timeZone: "America/New_York")
        var atWake = 10.0
        for _ in 0..<30 {
            for m in 0..<1440 {
                atWake = minute(atWake, asleep: m >= 1440 - 15 * quarterHours, need: need)
            }
        }
        let cases = [(local.day(2026, 3, 8), 60, 12.8), (local.day(2026, 11, 1), -60, 20.8)]
        for (midnight, jump, phase) in cases {
            func instant(_ m: Int) -> Date { midnight.addingTimeInterval(Double(m * 60)) }
            // Long initial wake, a nap, a broken night, then an afternoon nap.
            // Transitions off the sample grid must still take effect exactly.
            let fragments = [-540 ..< -517, -41..<78, 102..<327, 783..<804]
            let intervals = fragments.map { DateInterval(start: instant($0.lowerBound), end: instant($0.upperBound)) }
            let previousWake = -41 * 60
            var input = AlertnessInput(sleep: intervals.reversed(), sleepNeedHours: need,
                                       acrophaseHours: phase, calendar: local.calendar)
            input.initialWake = instant(previousWake)
            let length = 1440 - jump
            let samples = ThreeProcessModel().predict(input, from: midnight, to: instant(length - 1), step: 300)
            try #require(samples.count == length / 5)
            var s = atWake
            var maxError = 0.0
            for m in previousWake..<length {
                let asleep = fragments.contains { $0.contains(m) }
                if m >= 0, m.isMultiple(of: 5) {
                    let sample = samples[m / 5]
                    let hour = Double(m < 120 ? m : m + jump) / 60
                    let c = 2.5 * cos(.pi * (hour - phase) / 12)
                    let u = -0.5 - 0.5 * cos(.pi * (hour - (phase - 3)) / 6)
                    try #require(sample.time == instant(m))
                    try #require(sample.isAsleep == asleep)
                    try #require(sample.alertness.isFinite)
                    maxError = max(maxError, abs(sample.homeostatic - s), abs(sample.alertness - (s + c + u)))
                }
                s = minute(s, asleep: asleep, need: need)
            }
            #expect(maxError < 0.00001)
        }
    }

    @Test(arguments: ["regular", "short", "deprived", "shifted"])
    func compareEveryFiveMinutes(_ preset: String) throws {
        // Each history begins with a regular 23:00–07:00 night. Establish the
        // periodic starting value numerically, without using steadyState().
        var s = 10.0
        for _ in 0..<30 {
            for m in 0..<1440 { s = minute(s, asleep: m < 480) }
        }
        let day = clock.day(2026, 4, 21)
        var sleep: [DateInterval] = []
        for i in 0..<21 {
            if i == 20 && preset == "deprived" { continue }
            let midnight = clock.adding(days: i - 20, to: day)
            let late = i >= 7 && (preset == "short" || preset == "shifted")
            let start = midnight.addingTimeInterval(late ? 3600 : -3600)
            sleep.append(DateInterval(start: start, duration: late && preset == "short" ? 21600 : 28800))
        }
        let phase = preset == "short" ? 17.8 : preset == "shifted" ? 18.8 : 16.8
        let input = AlertnessInput(sleep: sleep, sleepNeedHours: 8, acrophaseHours: phase,
                                   calendar: clock.calendar)
        let samples = ThreeProcessModel().predict(input, from: day, to: day.addingTimeInterval(86399), step: 300)
        try #require(samples.count == 288)
        var time = sleep[0].start
        var maxError = 0.0
        var night = 0
        for sample in samples {
            while time < sample.time {
                if night < sleep.count && time >= sleep[night].end { night += 1 }
                let asleep = night < sleep.count && time >= sleep[night].start
                s = minute(s, asleep: asleep)
                time = time.addingTimeInterval(60)
            }
            let hour = time.timeIntervalSince(day) / 3600
            let c = 2.5 * cos(.pi * (hour - phase) / 12)
            // Equivalent trough-based form from Åkerstedt et al. (2004), p. A76.
            let u = -0.5 - 0.5 * cos(.pi * (hour - (phase - 3)) / 6)
            try #require(sample.alertness.isFinite)
            maxError = max(maxError, abs(sample.alertness - (s + c + u)))
        }
        // Numerical tolerance in model units, well below the CLI's 0.001 output resolution.
        #expect(maxError < 0.00001)
    }
}
