import Foundation
import Testing
@testable import SleepScience

struct ForecastVariantTests {
    let clock = TestClock()

    @Test func phaseScenariosStaySeparateFromTheObservedSchedule() {
        let input = AlertnessInput(sleep: [], sleepNeedHours: 8, acrophaseHours: 18.8, calendar: clock.calendar)
        #expect(ForecastVariant.scenarios.map { $0.phaseHours(for: input) } ==
            [18.8, 16.8, 14.61, 14.61, 15.28, 15.28, 15.95, 15.95, 16.62, 16.62])
    }

    @Test func sameSleepHistoryAndClockAcrossVariants() {
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 4, 1), nights: 21,
                                              onset: ClockTime(hour: 1, minute: 0), hours: 8)
        let day = EnergyForecaster(calendar: clock.calendar).forecast(episodes: episodes, for: clock.day(2026, 4, 21))
        let input = SleepHistory.modelInput(days: day.inputDays, schedule: day.schedule, sleepNeedHours: 8,
                                            acrophaseHours: day.schedule.acrophaseHours(), calendar: clock.calendar)
        func curve(_ variant: ForecastVariant) -> [AlertnessSample] {
            variant.predict(input, from: day.wake, to: day.bedtime, step: DisplayConventions.sampleInterval)
        }
        #expect(curve(.app) == day.curve)
        #expect(curve(.fixed5c) != day.curve)
        for variant in ForecastVariant.scenarios {
            let samples = curve(variant)
            #expect(samples.map(\.time) == day.curve.map(\.time))
            #expect(samples.map(\.homeostatic) == day.curve.map(\.homeostatic))
            #expect(samples.allSatisfy { $0.inertia == 0 })
        }
        for type in IngreCircadianType.allCases {
            let withU = curve(.withUltradian6c(type))
            let withoutU = curve(.withoutUltradian6d(type))
            #expect(withU.map(\.circadian) == withoutU.map(\.circadian))
            #expect(withU.contains { $0.ultradian < 0 })
            #expect(withoutU.allSatisfy { $0.ultradian == 0 && $0.alertness == $0.homeostatic + $0.circadian })
        }
    }
}
