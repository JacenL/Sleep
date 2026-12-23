import Foundation
import SleepScience
import SwiftData
import Testing
@testable import Sleep

@MainActor
struct SetupAnswerTests {
    @Test func rhythmAnswerReachesEveryForecast() async throws {
        let env = AppEnvironment.preview(.regular)
        let dashboard = Dashboard(environment: env)
        await dashboard.refresh()
        let before = try #require(dashboard.snapshot?.forecast)
        #expect(before.circadianType == nil)

        try env.saveWakePreferences(.init(), answers: SetupAnswers(targetHours: 8, fallAsleepMinutes: 0, circadianType: .morning))
        await dashboard.refresh()
        let after = try #require(dashboard.snapshot?.forecast)
        #expect(after.circadianType == .morning)
        #expect(after.curve != before.curve)

        let yesterday = Calendar.current.startOfDay(offsetBy: -1, from: .now)
        let detail = DayDetailModel(record: SleepDay(day: yesterday), environment: env)
        await detail.load()
        #expect(detail.forecast?.circadianType == .morning)
    }

    @Test func notSureReturnsToTheSleepMidpoint() throws {
        let env = AppEnvironment.preview(.regular)
        try env.saveWakePreferences(.init(), answers: SetupAnswers(circadianType: .evening))
        #expect(env.settings().circadianType == .evening)
        try env.saveWakePreferences(.init(), answers: SetupAnswers(circadianType: nil))
        #expect(env.settings().circadianType == nil)
    }

    @Test func savingOnlyThePlanKeepsTheAnswers() throws {
        let env = AppEnvironment.preview(.regular)
        try env.saveWakePreferences(.init(), answers: SetupAnswers(targetHours: 7.5, fallAsleepMinutes: 15, circadianType: .extremeEvening))
        try env.saveWakePreferences(.init(fixedWake: ClockTime(hour: 6, minute: 30)))
        #expect(env.settings().circadianType == .extremeEvening)
        #expect(env.settings().sleepNeedHours == 7.5 && env.settings().fallAsleepMinutes == 15)
    }

    /// Ratings made under different answers come from different curves, so they must never be paired.
    @Test func checkInsRecordWhichCurveTheySaw() {
        let now = Date.now
        let reading = AlertnessReading(wakingDay: now, predicted: 12, clockOnly: 1, restedFraction: 0.9, limitedHistory: false)
        func version(_ type: IngreCircadianType?) -> String {
            AlertnessCheck(date: now, calendar: .current, rating: 3, reading: reading, plan: nil, circadianType: type).modelVersion
        }
        #expect(version(nil) == "tpm-v1.2")
        #expect(version(.morning) != version(nil) && version(.morning) != version(.evening))
    }

    @Test func setupIsNeverOfferedOnInventedData() async {
        let dashboard = Dashboard(environment: .preview(.empty))
        await dashboard.refresh()
        dashboard.offerSetup()
        #expect(!dashboard.showSetup)
    }
}
