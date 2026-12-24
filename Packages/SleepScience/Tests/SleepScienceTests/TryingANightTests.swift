import Foundation
@testable import SleepScience
import Testing

/// "What if I went to bed then?" must be the ordinary forecast with a supposed night in it, and nothing else.
struct TryingANightTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private var tonight: Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 23))! }

    /// Fourteen nights in bed from 23:00 to 07:00, the last one ending on 10 March.
    private var history: [SleepEpisode] {
        (1...14).map { back in
            let start = calendar.date(byAdding: .day, value: -back, to: tonight)!
            return SleepEpisode(fragments: [DateInterval(start: start, duration: 8 * 3600)], quality: .estimated, origins: [.motionDetected])
        }
    }
    private func forecaster(allowance: TimeInterval = 0) -> EnergyForecaster {
        EnergyForecaster(circadianType: nil, calendar: calendar, estimates: .live, fallAsleepAllowance: allowance)
    }
    private func inBed(_ hours: Double, from start: Date? = nil) -> DateInterval { DateInterval(start: start ?? tonight, duration: hours * 3600) }

    @Test func aTriedNightGivesTheSameDayAsTheSameNightRecorded() {
        let model = forecaster()
        let recorded = SleepEpisode(fragments: [inBed(6)], quality: .estimated, origins: [.motionDetected])
        let tried = model.forecast(trying: inBed(6), episodes: history)
        let real = model.forecast(episodes: history + [recorded], for: inBed(6).end)
        #expect(tried.curve == real.curve)
        #expect(tried.todayPercent == real.todayPercent)
        #expect(tried.wake == inBed(6).end)
    }

    @Test func lessTimeInBedNeverPredictsAHigherPeak() {
        let model = forecaster()
        // The same wake time, going to bed later and later.
        let peaks = stride(from: 9.0, through: 3, by: -1).map { hours in
            model.forecast(trying: inBed(hours, from: inBed(8).end.addingTimeInterval(-hours * 3600)), episodes: history).todayPercent
        }
        #expect(zip(peaks, peaks.dropFirst()).allSatisfy { $0 >= $1 })
        #expect(peaks.first! - peaks.last! > 0.02)
    }

    @Test func aNightAlreadyRecordedIsReplacedAndNotCountedTwice() {
        let model = forecaster()
        let overlapping = SleepEpisode(fragments: [inBed(8)], quality: .estimated, origins: [.motionDetected])
        #expect(model.forecast(trying: inBed(5), episodes: history + [overlapping]).curve == model.forecast(trying: inBed(5), episodes: history).curve)
    }

    @Test func timeToFallAsleepComesOffTheStartAsItDoesForARealNight() {
        let allowance: TimeInterval = 20 * 60
        let model = forecaster(allowance: allowance)
        let trimmed = SleepEpisode(fragments: [DateInterval(start: tonight.addingTimeInterval(allowance), end: inBed(8).end)], quality: .estimated, origins: [.motionDetected])
        #expect(model.forecast(trying: inBed(8), episodes: history).curve == model.forecast(episodes: history + [trimmed], for: inBed(8).end).curve)
    }

    @Test func theCatFollowsTheLevelBetweenTheTwoGuides() {
        let low = ThreeProcessParameters.published.sleepinessThreshold, peak = low + 6
        func rest(_ alertness: Double, asleep: Bool = false) -> Double {
            DisplayConventions.catRest(alertness: alertness, referencePeak: peak, isAsleep: asleep)
        }
        #expect(rest(peak) == 0)
        #expect(rest(peak + 1) == 0)
        #expect(rest(low) == DisplayConventions.catDrowsiest)
        #expect(rest(low - 1) == DisplayConventions.catDrowsiest)
        #expect(rest(low + 3) > rest(low + 4))
        // Only outside the waking day does it lie all the way down.
        #expect(rest(peak, asleep: true) == 1)
        #expect(DisplayConventions.catDrowsiest < 0.9)
    }
}
