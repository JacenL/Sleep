import Foundation
import Testing
@testable import Sleep

@Test @MainActor func dashboardFixtures() async throws {
    for history in FixtureSleepStore.History.allCases {
        let dashboard = Dashboard(environment: .preview(history))
        await dashboard.refresh()
        let snapshot = try #require(dashboard.snapshot)
        #expect(snapshot.recent.count == 14)
        #expect((snapshot.forecast == nil) == (history == .empty))
        if history == .short { #expect(snapshot.ledger.balanceHours == 35) }
        if history == .regular {
            #expect(snapshot.ledger.balanceHours == 0)
            #expect(snapshot.regularity?.index == 100)
        }
        if history == .sparse {
            #expect(snapshot.ledger.daysWithoutData == 9)
            #expect(snapshot.regularity == nil)
        }
    }
}

@Test @MainActor func targetUpdatesDebt() async throws {
    let env = AppEnvironment.preview(.regular)
    let settings = SleepDataViewModel(env: env)
    await settings.load()
    settings.sleepNeed = 8.25
    let dashboard = Dashboard(environment: env)
    await dashboard.refresh()
    #expect(dashboard.snapshot?.ledger.balanceHours == 3.5)
}

@Test @MainActor func rootViewConstructs() { _ = RootView() }

@Test @MainActor func quietHoursUseOneQueryAndActiveHoursKeepFiveMinuteResolution() async {
    let start = Date(timeIntervalSinceReferenceDate: 0)
    let range = DateInterval(start: start, duration: 2 * 3600 + 120)
    var queries = 0
    let result = await CoreMotionHistoryProvider.stepHistory(in: range) { interval in
        queries += 1
        return interval.contains(start.addingTimeInterval(3660)) ? 7 : 0
    }
    #expect(queries == 15)
    #expect(result.count == 25)
    #expect(result[12].steps == 7)
    #expect(result.reduce(0) { $0 + $1.steps } == 7)
    #expect(result.last?.interval.end == range.end)
}

@Test @MainActor func incompleteHourFallsBackToSlices() async {
    let range = DateInterval(start: .now, duration: 3600)
    let result = await CoreMotionHistoryProvider.stepHistory(in: range) { interval in
        interval.duration > 300 ? nil : 1
    }
    #expect(result.map(\.steps) == Array(repeating: 1, count: 12))
}

@Test @MainActor func lateBedtimeKeepsForecastAfterMidnight() async throws {
    let calendar = Calendar.current
    let now = calendar.startOfDay(for: Date.now).addingTimeInterval(600)
    let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
    let fixture = FixtureSleepStore(.short, endingOn: yesterday)
    let history = try await CombinedSleepStore([fixture]).history(days: 28, endingAt: now, calendar: calendar)
    let snapshot = Dashboard.Snapshot(history, need: 8, now: now, calendar: calendar)
    let forecast = try #require(snapshot.forecast)
    #expect(forecast.day == calendar.startOfDay(for: yesterday))
    #expect(forecast.nowPercent != nil)
}

@Test func motionFlagsPreserveAmbiguityAndPrioritizeMovement() {
    #expect(CoreMotionHistoryProvider.state(moving: false, stationary: false, unknown: true) == .unknown)
    #expect(CoreMotionHistoryProvider.state(moving: true, stationary: true, unknown: false) == .moving)
    #expect(CoreMotionHistoryProvider.state(moving: false, stationary: true, unknown: false) == .still)
    #expect(CoreMotionHistoryProvider.state(moving: false, stationary: false, unknown: false) == .moving)
}
