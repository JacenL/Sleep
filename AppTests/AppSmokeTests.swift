import Foundation
import SleepScience
import Testing
@testable import Sleep

@MainActor
struct TimelineTests {
    private func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    /// The axis counts elapsed hours, so a bar is always as long as the sleep it stands for, whatever the clock did.
    @Test func barsKeepTheirLengthAcrossClockChanges() throws {
        for (zone, month, day, elapsed) in [
            ("America/New_York", 3, 8, 7.0),
            ("America/New_York", 4, 1, 8.0),
            ("America/New_York", 11, 1, 9.0),
            ("Australia/Lord_Howe", 10, 4, 7.5),
            ("Australia/Lord_Howe", 4, 5, 8.5),
        ] {
            let calendar = try calendar(zone)
            let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let rise = try #require(calendar.date(bySettingHour: 7, minute: 0, second: 0, of: midnight))
            let sleep = DateInterval(start: midnight.addingTimeInterval(-3600), end: rise)
            #expect(sleep.duration == elapsed * 3600)
            let axis = NightAxis([(midnight, sleep)], calendar: calendar)
            let span = axis.span(sleep, on: midnight, calendar: calendar)
            #expect(abs((span.upperBound - span.lowerBound) * (axis.upper - axis.lower) - elapsed) < 1e-9)
            #expect(abs(span.lowerBound - axis.position(hours: -1)) < 1e-9)
        }
    }

    @Test func repeatedClockTimesStayDistinct() throws {
        let calendar = try calendar("America/New_York")
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let first = midnight.addingTimeInterval(5400)
        let second = first.addingTimeInterval(3600)
        #expect(Formatting.duration(second.timeIntervalSince(first)) == "1 h")
        #expect(calendar.component(.hour, from: first) == calendar.component(.hour, from: second))
        let hour = DateInterval(start: first, end: second)
        let span = NightAxis([(midnight, hour)], calendar: calendar).span(hour, on: midnight, calendar: calendar)
        #expect(span.lowerBound < span.upperBound)
    }

    /// Sleeping past noon used to wrap to the other edge of the row.
    @Test func sleepPastNoonStaysInOnePiece() throws {
        let calendar = try calendar("America/New_York")
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 4)))
        let sleep = DateInterval(start: midnight.addingTimeInterval(4 * 3600), duration: 9.5 * 3600)
        let axis = NightAxis([(midnight, sleep)], calendar: calendar)
        let span = axis.span(sleep, on: midnight, calendar: calendar)
        #expect(span.lowerBound > 0 && span.upperBound < 1)
        #expect(axis.upper - axis.lower >= 12)
        #expect((2...5).contains(axis.ticks.count))
        #expect(axis.ticks.allSatisfy { (0...1).contains(axis.position(hours: Double($0))) })
    }

    @Test func anEmptyLogStillHasAnAxis() {
        let axis = NightAxis([], calendar: .current)
        #expect(axis.upper > axis.lower && !axis.ticks.isEmpty)
    }

    @Test func usualTimesLandWhereTheMatchingSleepDoes() throws {
        let calendar = try calendar("America/New_York")
        // An ordinary date, then both 2026 clock changes.
        for (month, day) in [(5, 4), (3, 8), (11, 1)] {
            let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let wake = ClockTime(hour: 7, minute: 15)
            let rise = try #require(wake.on(day: midnight, in: calendar))
            let night = DateInterval(start: midnight.addingTimeInterval(-1800), end: rise)
            let axis = NightAxis([(midnight, night)], calendar: calendar)
            #expect(axis.span(from: ClockTime(hour: 23, minute: 30), to: wake, on: midnight, calendar: calendar) == axis.span(night, on: midnight, calendar: calendar))
            // A bedtime after midnight belongs to the date itself.
            let late = try #require(axis.span(from: ClockTime(hour: 0, minute: 0), to: wake, on: midnight, calendar: calendar))
            #expect(abs(late.lowerBound - axis.position(hours: 0)) < 1e-9)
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
        // The fixture assumes this morning’s entire night has ended.
        await dashboard.refresh(now: ClockTime(hour: 14, minute: 0).on(day: .now, in: .current)!)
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
    // The fixture assumes this morning’s entire night has ended.
    await dashboard.refresh(now: ClockTime(hour: 14, minute: 0).on(day: .now, in: .current)!)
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
