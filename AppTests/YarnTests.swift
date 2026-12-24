import Foundation
@testable import Sleep
import SleepScience
import SwiftUI
import Testing

/// The drawing of the day has to say the same thing as the numbers beside it.
@MainActor
struct YarnTests {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    @Test func hourMarksFollowTheClockThroughADaylightSavingChange() throws {
        let calendar = calendar("America/New_York")
        // Clocks go back at 02:00 on this day, so 01:00 happens twice.
        let start = try #require(calendar.date(from: DateComponents(year: 2025, month: 11, day: 1, hour: 20)))
        let end = try #require(calendar.date(from: DateComponents(year: 2025, month: 11, day: 2, hour: 13)))
        let marks = YarnDay<EmptyView>.marks(from: start, to: end, calendar: calendar)
        #expect(marks.map { calendar.component(.hour, from: $0) } == [21, 0, 3, 6, 9, 12])
        // Midnight to three o’clock is four hours that night.
        #expect(marks[2].timeIntervalSince(marks[1]) == 4 * 3600)
    }

    @Test func hourMarksStayInsideTheDay() throws {
        let calendar = calendar("Asia/Tokyo")
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 4, hour: 9)))
        let end = start.addingTimeInterval(6 * 3600)
        // The ends themselves are written elsewhere: waking above the yarn, bedtime below it.
        #expect(YarnDay<EmptyView>.marks(from: start, to: end, calendar: calendar).map { calendar.component(.hour, from: $0) } == [12])
    }
}
