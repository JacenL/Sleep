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

extension SetupAnswerTests {
    @Test func caffeineEditsRefreshLiveForecastAndPreserveOldPredictions() async throws {
        let env = AppEnvironment.preview(.regular)
        let dashboard = Dashboard(environment: env)
        let calendar = Calendar.current
        let noon = ClockTime(hour: 12, minute: 0).on(day: .now, in: calendar)!
        let dose = noon.addingTimeInterval(-3600)
        let checks = AlertnessChecks(environment: env)
        await dashboard.refresh(now: noon)
        let original = try #require(dashboard.snapshot)
        let id = try env.logEvent(.caffeine, at: dose, caffeineMG: 80, now: noon)
        try checks.save(rating: 2, snapshot: original, now: noon)
        #expect(checks.entries.first?.rawAlertness == nil)
        await dashboard.refresh(now: noon)
        let adjusted = try #require(dashboard.snapshot)
        let forecast = try #require(adjusted.forecast)
        let reading = try #require(forecast.checkInReading(at: noon, calendar: calendar))
        let baseline = try #require(reading.sleepOnly)
        #expect(abs(reading.predicted - baseline - 1.25 / 0.6) < 0.00001)
        #expect(original.ledger.balanceHours == adjusted.ledger.balanceHours)
        #expect(forecast.referencePeak == original.forecast?.referencePeak)
        try checks.save(rating: 3, snapshot: adjusted, now: noon)
        let replacement = try env.logEvent(.caffeine, at: dose, caffeineMG: 40, replacing: id, now: noon)
        await dashboard.refresh(now: noon)
        let changed = try #require(dashboard.snapshot?.forecast?.checkInReading(at: noon, calendar: calendar))
        #expect(changed.predicted > baseline && changed.predicted < reading.predicted)
        try env.deleteNote(replacement)
        await dashboard.refresh(now: noon)
        #expect(dashboard.snapshot?.forecast?.curve == original.forecast?.curve)
        let saved = AlertnessChecks(environment: env)
        try saved.load()
        let entry = try #require(saved.entries.first { $0.rawAlertness != nil })
        #expect(entry.modelVersion == "tpm-v1.3-wc")
        #expect(entry.rawAlertness == reading.predicted)
        #expect(entry.sleepOnlyPrediction == baseline)
    }

    @Test func estimateSwitchesAndUnknownDoses() throws {
        let env = AppEnvironment.preview(.empty)
        let now = Date.now
        _ = try env.logEvent(.caffeine, at: now)
        _ = try env.logEvent(.caffeine, at: now, caffeineMG: 601)
        _ = try env.logEvent(.caffeine, at: now, caffeineMG: 80)
        _ = try env.logEvent(.exercise, at: now)
        let inputs = env.forecastEffects(through: now).values
        #expect(inputs.waking && inputs.caffeine && inputs.skipped == 2)
        #expect(inputs.doses.map(\.milligrams) == [80])
        #expect(env.forecastEffects(through: now.addingTimeInterval(-1)).values.doses.isEmpty)
        env.effects.caffeine = false
        #expect(env.forecastEffects(through: now).values == ShortTermEstimates(caffeine: false))
        env.effects.waking = false
        #expect(env.forecastEffects(through: now).values == .off)
        env.effects.reset()
        #expect(env.forecastEffects(through: now).values == inputs)
    }
}

/// The check-in shape shipped before the optional sleep-only comparator.
private enum PriorForecast {
    @Model
    final class AlertnessCheck {
        var recordedAt: Date
        var zone: String
        var modelVersion: String
        var rating: Int
        var targetHours: Double?
        var allowanceMinutes: Int?
        var wakingDay: Date?
        var rawAlertness: Double?
        var midpointPrediction: Double?
        var clockOnly: Double?
        var restedFraction: Double?
        var limitedHistory: Bool

        init() {
            recordedAt = Date(timeIntervalSinceReferenceDate: 36000)
            zone = "UTC"
            modelVersion = "tpm-v1.2"
            rating = 5
            limitedHistory = true
            rawAlertness = 9.25
            midpointPrediction = 8.5
        }
    }
}

extension SetupAnswerTests {
    @Test func existingRatingsUpgradeWithoutInventingSleepOnlyPredictions() throws {
        let disk = try DiskStore()
        do {
            let old = try disk.open(Schema([SleepEntry.self, NoSleepMark.self, DetectionSuppression.self,
                AppSettings.self, TrackingCheck.self, WakePreference.self, PriorForecast.AlertnessCheck.self,
                AppUse.self, JournalRecord.self, RestSession.self]))
            old.mainContext.insert(PriorForecast.AlertnessCheck())
            try old.mainContext.save()
        }
        let current = try disk.open()
        let rows = try current.mainContext.fetch(FetchDescriptor<AlertnessCheck>())
        #expect(rows.count == 1)
        let saved = try #require(rows.first)
        #expect(saved.modelVersion == "tpm-v1.2" && saved.rating == 5)
        #expect(saved.rawAlertness == 9.25 && saved.midpointPrediction == 8.5)
        #expect(saved.sleepOnlyPrediction == nil)
    }
}

extension SetupAnswerTests {
    @Test func coffeeLoggedAfterDrawingInvalidatesAnOtherwiseFreshCheckIn() async throws {
        let env = AppEnvironment.preview(.regular)
        let noon = ClockTime(hour: 12, minute: 0).on(day: .now, in: .current)!
        let dashboard = Dashboard(environment: env)
        await dashboard.refresh(now: noon)
        let before = try #require(dashboard.snapshot)
        let checks = AlertnessChecks(environment: env)
        let later = noon.addingTimeInterval(90)
        _ = try env.logEvent(.caffeine, at: noon.addingTimeInterval(30), caffeineMG: 70, now: later)
        try checks.save(rating: 5, snapshot: before, now: later)
        #expect(checks.entries.first?.rawAlertness == nil)
        await dashboard.refresh(now: later)
        try checks.save(rating: 5, snapshot: dashboard.snapshot, now: later)
        #expect(checks.entries.first?.rawAlertness != nil)
    }
}
