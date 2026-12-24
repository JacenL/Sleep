import Foundation
import SleepScience
import Testing
@testable import Sleep

/// The Repeated short nights card, from stored sleep to what it says.
@Suite @MainActor struct ShortNightTests {
    let calendar = Calendar.current
    var now: Date { calendar.startOfDay(for: .now).addingTimeInterval(12 * 3600) }

    private func snapshot(_ fixture: FixtureSleepStore.History, need: Double = 8) async throws -> Dashboard.Snapshot {
        let history = try await CombinedSleepStore([FixtureSleepStore(fixture, endingOn: now)]).history(days: 28, endingAt: now, calendar: calendar)
        return Dashboard.Snapshot(history, need: need, now: now, calendar: calendar)
    }

    @Test func steadyNightsAddNothingAndShortOnesDo() async throws {
        let steady = try #require(try await snapshot(.regular).shortNights?.entries.last)
        #expect(abs(steady.extraLapses) < 0.3)
        let short = try #require(try await snapshot(.short).shortNights?.entries.last)
        #expect(short.extraLapses > 4)
        #expect(try await snapshot(.sparse).shortNights == nil)
        #expect(try await snapshot(.empty).shortNights == nil)
    }

    /// The model was fitted to time in bed, so time allowed for falling asleep must not read as a shorter night.
    @Test func timeToFallAsleepIsStillTimeInBed() throws {
        let samples = (0..<14).map { offset -> SleepSample in
            let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: now))!
            let end = ClockTime(hour: 7, minute: 0).on(day: day, in: calendar)!
            return SleepSample(start: end.addingTimeInterval(-8 * 3600), end: end, kind: .inBed, source: "test", origin: .motionDetected)
        }
        let first = calendar.date(byAdding: .day, value: -13, to: now)!
        func view(_ minutes: Double) -> SleepHistoryView {
            SleepHistoryView(records: SleepRecords(samples: samples), firstDay: calendar.startOfDay(for: first), lastDay: now,
                             calendar: calendar, fallAsleepAllowance: minutes * 60)
        }
        let plain = Dashboard.Snapshot(view(0), need: 8, now: now, calendar: calendar)
        let allowed = Dashboard.Snapshot(view(45), need: 8, now: now, calendar: calendar)
        #expect(allowed.days != plain.days)
        #expect(allowed.shortNights != nil)
        #expect(allowed.shortNights == plain.shortNights)
    }

    /// It is a second model beside the forecast. Nothing the user has set changes it, and it changes nothing else.
    @Test func theTargetDoesNotMoveIt() async throws {
        #expect(try await snapshot(.irregular, need: 7).shortNights == snapshot(.irregular, need: 9).shortNights)
    }

    @Test func wording() {
        #expect(ShortNightBlock.headline(0) == "About the same")
        #expect(ShortNightBlock.headline(3) == "3 more")
        #expect(ShortNightBlock.headline(-1) == "1 fewer")
        #expect(ShortNightBlock.explanation(-1).hasPrefix("slow reaction on"))
        #expect(ShortNightBlock.explanation(2).hasPrefix("slow reactions on"))
    }
}
