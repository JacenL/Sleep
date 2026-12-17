import Foundation
import Testing
@testable import SleepScience

struct NightComparisonTests {
    let clock = TestClock()

    @Test func signedErrorsDoNotCancelInAbsoluteMetrics() throws {
        let reference = DateInterval(start: clock.date(2026, 4, 1, 23), end: clock.date(2026, 4, 2, 7))
        var report = NightComparison()
        for minutes in [-30, 10] {
            let start = reference.start.addingTimeInterval(Double(minutes) * 60)
            let end = reference.end.addingTimeInterval(600)
            report.add(diary: reference, phone: .interval(DateInterval(start: start, end: end)))
        }
        #expect(report.bedtime?.meanSignedMinutes == -10)
        #expect(report.bedtime?.meanAbsoluteMinutes == 20)
        #expect(report.bedtime?.medianAbsoluteMinutes == 20)
        #expect(report.riseTime?.meanSignedMinutes == 10)
        #expect(report.duration?.meanSignedMinutes == 20)
        report.add(diary: reference, phone: .interval(reference))
        #expect(report.bedtime?.medianAbsoluteMinutes == 10)
    }

    @Test func zeroAndMissingAreNeverTimeMeasurements() {
        let night = DateInterval(start: clock.date(2026, 4, 1, 23), end: clock.date(2026, 4, 2, 7))
        var report = NightComparison()
        report.add(diary: night, phone: .missing)
        report.add(diary: night, phone: .zero)
        report.add(diary: nil, phone: .zero)
        report.add(diary: nil, phone: .interval(night))
        report.add(diary: nil, phone: .missing)
        #expect(report.nights == 5)
        #expect(report.diaryZeros == 3)
        #expect(report.falseZeros == 1)
        #expect(report.falseIntervals == 1)
        #expect(report.matchingZeros == 1)
        #expect(report.missing == 2)
        #expect(report.missingOnDiaryZeros == 1)
        #expect(report.pairs == 0)
        #expect(report.duration == nil)
    }

    @Test func ruleComparisonsShareTheSameDenominators() {
        let night = DateInterval(start: clock.date(2026, 4, 1, 23), end: clock.date(2026, 4, 2, 7))
        let early = DateInterval(start: night.start.addingTimeInterval(-1200), end: night.end)
        let late = DateInterval(start: night.start.addingTimeInterval(600), end: night.end)
        var report = InterruptionComparison()
        report.add(diary: night, standard: .interval(night), longerGap: nil)
        report.add(diary: night, standard: .interval(late), longerGap: .interval(early))
        report.add(diary: night, standard: .interval(night), longerGap: .zero)
        report.add(diary: night, standard: .missing, longerGap: .interval(night))
        report.add(diary: nil, standard: .interval(night), longerGap: .zero)
        report.add(diary: nil, standard: .missing, longerGap: .missing)
        #expect(report.singleReplays == 1)
        #expect(report.nights == 5)
        #expect(report.differingResults == 4)
        #expect(report.standard.missing == 2)
        #expect(report.standard.falseIntervals == 1)
        #expect(report.longerGap.matchingZeros == 1)
        #expect(report.longerGap.falseZeros == 1)
        #expect(report.standard.pairs == 2 && report.longerGap.pairs == 2)
        #expect(report.pairs == 1 && report.matchedLongerGap.pairs == 1)
        #expect(report.matchedStandard.duration?.meanSignedMinutes == -10)
        #expect(report.matchedLongerGap.duration?.meanSignedMinutes == 20)
    }
}
