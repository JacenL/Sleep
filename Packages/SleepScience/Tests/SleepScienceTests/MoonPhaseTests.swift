import Foundation
import Testing
@testable import SleepScience

struct MoonPhaseTests {
    /// Eclipses fix the true phase: solar at new moon, lunar at full moon.
    @Test(arguments: [
        ("2017-08-21T18:26:00Z", 0.0), ("2024-04-08T18:17:00Z", 0.0), ("2026-08-12T17:46:00Z", 0.0),
        ("2022-11-08T10:59:00Z", 0.5), ("2025-03-14T06:59:00Z", 0.5), ("2026-03-03T11:34:00Z", 0.5),
    ]) func matchesEclipses(_ instant: String, _ expected: Double) throws {
        let date = try #require(ISO8601DateFormatter().date(from: instant))
        let difference = abs(MoonPhase.cycle(at: date) - expected)
        // 15 hours of a 29.5-day cycle.
        #expect(min(difference, 1 - difference) < 15.0 / 24 / 29.53)
    }

    @Test func staysInRangeBeforeAndAfterTheEpoch() {
        for year in stride(from: -2_000_000_000.0, through: 4_000_000_000, by: 123_456_789) {
            #expect((0..<1).contains(MoonPhase.cycle(at: Date(timeIntervalSince1970: year))))
        }
    }
}
