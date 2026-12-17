import Accessibility
import Foundation
import SleepScience
import Testing
@testable import Sleep

/// Invented nights only, relative to today because the stores read the device calendar.
@MainActor
struct DayDetailTests {
    private let calendar = Calendar.current
    private func day(_ offset: Int) -> Date { calendar.startOfDay(offsetBy: offset, from: .now) }
    private func time(_ offset: Int, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day(offset))!
    }
    private func model(_ offset: Int, _ environment: AppEnvironment) -> DayDetailModel {
        DayDetailModel(record: SleepDay(day: day(offset)), environment: environment)
    }

    @Test func laterNightsCannotChangeAnEarlierForecast() async throws {
        let environment = AppEnvironment.preview(.empty)
        for offset in -12 ... -3 { try environment.manual.add(start: time(offset - 1, 23), end: time(offset, 7)) }
        let detail = model(-3, environment)
        await detail.load()
        let before = try #require(detail.forecast)
        #expect(before.day == day(-3))
        #expect(before.wake == time(-3, 7))
        #expect(before.nowPercent == nil)
        // Two very different nights after the date on screen.
        try environment.manual.add(start: time(-2, 5), end: time(-2, 9))
        try environment.manual.markNoSleep(nightEndingOn: day(-1))
        await detail.load()
        #expect(detail.forecast?.curve == before.curve)
        #expect(detail.forecast?.schedule == before.schedule)
        // An earlier night does belong in the calculation.
        try environment.manual.markNoSleep(nightEndingOn: day(-4))
        await detail.load()
        #expect(detail.forecast?.curve != before.curve)
    }

    @Test func todayMatchesTheEnergyScreen() async throws {
        let environment = AppEnvironment.preview(.regular)
        let dashboard = Dashboard(environment: environment)
        let now = time(0, 12)
        await dashboard.refresh(now: now)
        let detail = model(0, environment)
        await detail.load(now: now)
        let energy = try #require(dashboard.snapshot?.forecast)
        #expect(detail.forecast?.curve == energy.curve)
        #expect(detail.forecast?.todayPercent == energy.todayPercent)
    }

    @Test func editsStayOnTheirDay() async throws {
        let environment = AppEnvironment.preview(.empty)
        let detail = model(-2, environment)
        await detail.load()
        #expect(detail.forecast == nil)
        #expect(detail.canMarkNoSleep)

        await detail.setNoSleep(true)
        #expect(detail.markedByHand)
        #expect(detail.record.noSleepMarked)
        #expect(!detail.canMarkNoSleep)

        // A typed night replaces the mark.
        await detail.save(nil, start: time(-3, 23), end: time(-2, 6))
        #expect(!detail.markedByHand)
        #expect(detail.entries.count == 1)
        #expect(detail.record.totalSleep == 7 * 3600)

        let typed = try #require(detail.entries.first)
        await detail.save(typed, start: time(-3, 22), end: time(-2, 6))
        #expect(detail.record.totalSleep == 8 * 3600)
        let total = try environment.manual.entries().count
        #expect(total == 1)

        let neighbour = model(-1, environment)
        await neighbour.load()
        #expect(neighbour.entries.isEmpty)
        #expect(!neighbour.record.hasNightData)

        await detail.delete(typed)
        #expect(detail.entries.isEmpty)
        #expect(!detail.record.hasNightData)
        #expect(detail.error == nil)
    }

    @Test func alertnessAudioGraphUsesTheDisplayedPercentage() async throws {
        let detail = model(-1, .preview(.irregular))
        await detail.load()
        let forecast = try #require(detail.forecast)
        let chart = AlertnessAudioGraph(forecast: forecast).makeChartDescriptor()
        let points = try #require(chart.series.first).dataPoints
        #expect(points.count == forecast.curve.count)
        let top = points.compactMap { $0.yValue?.__number }.max()
        #expect(abs((top ?? 0) - forecast.todayPercent * 100) < 0.0001)
        for (point, sample) in zip(points, forecast.curve) { #expect((point.yValue == nil) == sample.isAsleep) }
    }

    @Test func debtAudioGraphNamesMissingNights() async throws {
        let environment = AppEnvironment.preview(.sparse)
        let dashboard = Dashboard(environment: environment)
        await dashboard.refresh()
        let ledger = try #require(dashboard.snapshot?.ledger)
        let points = try #require(DebtAudioGraph(ledger: ledger).makeChartDescriptor().series.first).dataPoints
        #expect(points.count == ledger.entries.count)
        #expect(points.count { $0.label == "No night recorded" } == ledger.daysWithoutData)
    }
}

@MainActor
struct MonthTests {
    private static let santiago: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Santiago")!
        return calendar
    }()
    private func date(_ calendar: Calendar, _ month: Int, _ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    /// Midnight on 6 September doesn't exist in Santiago.
    @Test func everyDateAppearsOnceAcrossAClockChange() async throws {
        let calendar = Self.santiago
        let container = Persistence.inMemory()
        let environment = AppEnvironment(container: container, healthKit: nil, motion: FakeMotionHistoryProvider())
        for day in [1, 6, 7, 30] {
            let wake = date(calendar, 9, day, 7)
            container.mainContext.insert(SleepEntry(start: wake.addingTimeInterval(-7 * 3600), end: wake, origin: .typed, status: .complete))
        }
        let model = MonthModel(environment: environment, now: date(calendar, 10, 15, 12), calendar: calendar)
        model.move(by: -1, now: date(calendar, 10, 15, 12))
        await model.load(now: date(calendar, 10, 15, 12))
        #expect(model.dayCount == 30)
        #expect(model.days.map(\.day) == (0..<30).map(model.date))
        #expect(model.days.filter(\.hasData).map { calendar.component(.day, from: $0.day) } == [1, 6, 7, 30])
        #expect(model.days.filter(\.hasData).allSatisfy { $0.totalSleep == 7 * 3600 })
    }

    @Test func futureDatesStayBlankAndMonthsStopAtTheCurrentOne() async throws {
        let calendar = Self.santiago
        let now = date(calendar, 3, 10, 12)
        let model = MonthModel(environment: .preview(.empty), now: now, calendar: calendar)
        await model.load(now: now)
        #expect(model.days.count == 10)
        model.move(by: 1, now: now)
        #expect(model.first == date(calendar, 3, 1, 0))
        // Back across a year boundary, then forward again.
        model.move(by: -4, now: now)
        #expect(calendar.dateComponents([.year, .month], from: model.first) == DateComponents(year: 2025, month: 11))
        #expect(!model.hasLoaded)
        model.move(by: 4, now: now)
        #expect(model.isCurrent(now: now))
    }
}
