import Foundation
import Testing
@testable import SleepScience

/// The morning or evening answer selects Ingre et al. (2014) model 6d as published.
struct CircadianTypeTests {
    let clock = TestClock()

    private func history(hour: Int = 23, hours: Double = 8) -> [SleepEpisode] {
        clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 21, onset: ClockTime(hour: hour, minute: 0), hours: hours)
    }

    @Test func unansweredKeepsTheExistingForecast() {
        let today = clock.day(2026, 4, 21)
        let before = EnergyForecaster(calendar: clock.calendar).forecast(episodes: history(hour: 1), for: today)
        let after = EnergyForecaster(circadianType: nil, calendar: clock.calendar).forecast(episodes: history(hour: 1), for: today)
        #expect(before.curve == after.curve)
        #expect(before.referencePeak == after.referencePeak)
        #expect(before.events == after.events)
    }

    @Test(arguments: IngreCircadianType.allCases) func answerUsesThePublishedComponents(_ type: IngreCircadianType) {
        let day = EnergyForecaster(circadianType: type, calendar: clock.calendar)
            .forecast(episodes: history(), for: clock.day(2026, 4, 21))
        for sample in day.curve {
            // Equations 1.1 and 1.7, written out again rather than calling the model.
            let hour = sample.time.timeIntervalSince(clock.calendar.startOfDay(for: sample.time)) / 3600
            let circadian = 2.5 * cos(2 * .pi * (hour - type.phaseHours) / 24)
            #expect(abs(sample.circadian - circadian) < 1e-9)
            #expect(sample.ultradian == 0 && sample.inertia == 0)
            let sum: Double = sample.homeostatic + circadian
            #expect(abs(sample.alertness - sum) < 1e-9)
        }
        // A rested regular sleeper still reaches their own rested peak.
        #expect(abs(day.todayPercent - 1) < 0.005)
    }

    @Test func eveningTypesPeakLaterOnTheSameSleep() throws {
        let peaks = try IngreCircadianType.allCases.map { type in
            let day = EnergyForecaster(circadianType: type, calendar: clock.calendar)
                .forecast(episodes: history(), for: clock.day(2026, 4, 21))
            return try #require(day.curve.max { $0.alertness < $1.alertness }?.time)
        }
        #expect(peaks == peaks.sorted() && Set(peaks).count == peaks.count)
    }

    @Test func answerReplacesTheMidpointShift() throws {
        // Three hours later to bed moves the midpoint heuristic. It must not move a published phase.
        let today = clock.day(2026, 4, 21)
        let late = EnergyForecaster(circadianType: .evening, calendar: clock.calendar).forecast(episodes: history(hour: 2), for: today)
        let noon = try #require(late.curve.min { abs($0.circadian - 2.5) < abs($1.circadian - 2.5) })
        let hour = noon.time.timeIntervalSince(clock.calendar.startOfDay(for: noon.time)) / 3600
        #expect(abs(hour - IngreCircadianType.evening.phaseHours) < 0.05)
    }

    @Test func checkInsReadTheSameCurve() throws {
        let day = EnergyForecaster(circadianType: .morning, calendar: clock.calendar)
            .forecast(episodes: history(), for: clock.day(2026, 4, 21))
        let sample = day.curve[60]
        let reading = try #require(day.checkInReading(at: sample.time, calendar: clock.calendar))
        #expect(abs(reading.predicted - sample.alertness) < 1e-9)
    }

    /// The low-energy event uses the 7 from the original scale. In both fits of Table 2 a score of 7 maps to nearly
    /// the same rating (5c: 9.68 − 0.46·7, 6d: 9.56 − 0.43·7), so the level keeps its meaning without U.
    @Test func thresholdMeansTheSameInBothFits() {
        let fixed = 9.68 - 0.46 * 7.0
        let adjusted = 9.56 - 0.43 * 7.0
        #expect(abs(fixed - adjusted) < 0.1)
        #expect(ThreeProcessParameters.typeAdjusted.sleepinessThreshold == ThreeProcessParameters.published.sleepinessThreshold)
    }
}
