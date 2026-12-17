import Foundation
import SleepScience
import Testing
@testable import Sleep

@MainActor
struct TimelineTests {
    @Test func noonToNoonUsesLocalClockChanges() throws {
        for (zone, month, day, hours) in [
            ("America/New_York", 3, 8, 23.0),
            ("America/New_York", 4, 1, 24.0),
            ("America/New_York", 11, 1, 25.0),
            ("Australia/Lord_Howe", 10, 4, 23.5),
            ("Australia/Lord_Howe", 4, 5, 24.5),
        ] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: zone))
            let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let scale = SleepTimelineScale(day: midnight, calendar: calendar)
            let rise = try #require(calendar.date(bySettingHour: 7, minute: 0, second: 0, of: midnight))
            let sleep = DateInterval(start: midnight.addingTimeInterval(-3600), end: rise)
            #expect(scale.midnightPosition == 12 / hours)
            #expect(scale.spans(for: sleep) == [(11 / hours)..<((hours - 5) / hours)])
            let nap = DateInterval(start: rise.addingTimeInterval(7 * 3600), duration: 1800)
            #expect(scale.spans(for: nap) == [(2 / hours)..<(2.5 / hours)])
        }
    }

    @Test func repeatedClockTimesStayDistinct() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let scale = SleepTimelineScale(day: midnight, calendar: calendar)
        let first = midnight.addingTimeInterval(5400)
        let second = first.addingTimeInterval(3600)
        #expect(Formatting.duration(second.timeIntervalSince(first)) == "1 h")
        #expect(calendar.component(.hour, from: first) == calendar.component(.hour, from: second))
        #expect(scale.spans(for: DateInterval(start: first, end: second)) == [0.54..<0.58])
    }

    @Test func napCrossingNoonSplitsWithoutInventingTime() throws {
        let calendar = Calendar(identifier: .gregorian)
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 4, hour: 12)))
        let scale = SleepTimelineScale(day: noon, calendar: calendar)
        let start = noon.addingTimeInterval(-1800)
        let before: Range<Double> = (47.0 / 48)..<1
        let after: Range<Double> = 0..<(1.0 / 48)
        #expect(scale.spans(for: DateInterval(start: start, duration: 3600)) == [before, after])
        #expect(scale.spans(for: DateInterval(start: start, end: noon)) == [before])
        #expect(scale.spans(for: DateInterval(start: start, duration: 0)).isEmpty)
        #expect(scale.spans(for: DateInterval(start: start, duration: 90000)) == [0..<1])
    }

    @Test func usualTimesLandWhereTheMatchingSleepDoes() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // An ordinary date, then both 2026 clock changes.
        for (month, day) in [(5, 4), (3, 8), (11, 1)] {
            let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let scale = SleepTimelineScale(day: midnight, calendar: calendar)
            let onset = ClockTime(hour: 23, minute: 30), wake = ClockTime(hour: 7, minute: 15)
            let night = DateInterval(start: midnight.addingTimeInterval(-1800), end: try #require(wake.on(day: midnight, in: calendar)))
            let span = try #require(scale.spans(for: night).first)
            #expect(scale.position(of: onset) == span.lowerBound)
            #expect(abs((scale.position(of: wake) ?? 0) - span.upperBound) < 1e-9)
            // A bedtime after midnight belongs to the date itself.
            #expect(scale.position(of: ClockTime(hour: 0, minute: 0)) == scale.midnightPosition)
        }
    }

    @Test func monthAndTimelineRoundTheSameMinute() {
        #expect(Formatting.compactDuration(28785) == "8:00")
        #expect(Formatting.duration(28785) == "8 h")
        #expect(Formatting.compactDuration(28769) == "7:59")
        #expect(Formatting.compactDuration(331) == "0:06")
        #expect(Formatting.compactDuration(0) == "0:00")
    }
}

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

@Test @MainActor func unavailableStepSlicesAreNotRecordedAsMeasuredZeros() async {
    let start = Date(timeIntervalSinceReferenceDate: 0)
    let result = await CoreMotionHistoryProvider.stepHistory(in: DateInterval(start: start, duration: 900)) { range in
        if range.duration > 300 { return 7 }
        if range.start == start { return nil }
        return range.end == start.addingTimeInterval(900) ? 7 : 0
    }
    #expect(result.map(\.steps) == [0, 7])
    #expect(result.first?.interval.start == start.addingTimeInterval(300))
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
    #expect(CoreMotionHistoryProvider.state(moving: false, stationary: false, unknown: false) == .unclassified)
}
