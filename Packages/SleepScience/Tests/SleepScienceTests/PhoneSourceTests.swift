import Foundation
import Testing
@testable import SleepScience

/// SCIENCE.md section 3 rules 5a, 7 and 8, and the motion-suggestion convention of section 3.1.
struct PhoneSourceTests {
    let clock = TestClock()

    // MARK: Rule 5a: phone-only sources are time in bed

    @Test func automationNightIsEstimatedTimeInBed() {
        let samples = [SleepSample(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7), kind: .inBed,
                                   source: "shortcut", origin: .automation)]
        let episodes = EpisodeMerger.episodes(from: samples)
        #expect(episodes.count == 1)
        #expect(episodes[0].quality == .estimated)
        #expect(episodes[0].origins == [.automation])
        #expect(episodes[0].asleepDuration == .hours(8))
    }

    @Test func automationIsIgnoredWhereAsleepSamplesExist() {
        let samples = [
            SleepSample(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7), kind: .inBed,
                        source: "shortcut", origin: .automation),
            SleepSample(start: clock.date(2026, 5, 2, 0), end: clock.date(2026, 5, 2, 6), kind: .asleep, source: "watch"),
        ]
        let episodes = EpisodeMerger.episodes(from: samples)
        #expect(episodes.count == 1)
        #expect(episodes[0].quality == .recorded)
        #expect(episodes[0].asleepDuration == .hours(6))
    }

    @Test func phoneSourcesArePreferredOverHealthKitInBed() {
        let samples = [
            SleepSample(start: clock.date(2026, 5, 1, 22), end: clock.date(2026, 5, 2, 8), kind: .inBed, source: "other"),
            SleepSample(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7), kind: .inBed,
                        source: "motion", origin: .motionConfirmed),
        ]
        let episodes = EpisodeMerger.episodes(from: samples)
        #expect(episodes.count == 1)
        // HealthKit in-bed still fills the time the phone source does not cover, joined into one episode.
        #expect(episodes[0].span == DateInterval(start: clock.date(2026, 5, 1, 22), end: clock.date(2026, 5, 2, 8)))
        #expect(episodes[0].origins == [.healthKit, .motionConfirmed])
        #expect(episodes[0].quality == .estimated)
    }

    @Test func typedEntryOverridesAutomation() {
        let samples = [
            SleepSample(start: clock.date(2026, 5, 1, 22), end: clock.date(2026, 5, 2, 9), kind: .inBed,
                        source: "shortcut", origin: .automation),
            SleepSample(start: clock.date(2026, 5, 1, 23, 30), end: clock.date(2026, 5, 2, 6, 30), kind: .asleep,
                        source: "me", origin: .typed),
        ]
        let episodes = EpisodeMerger.episodes(from: samples)
        #expect(episodes.count == 1)
        #expect(episodes[0].asleepDuration == .hours(11))
        #expect(episodes[0].origins == [.automation, .typed])
        #expect(episodes[0].quality == .estimated)
    }

    // MARK: Rule 7: "I didn't sleep"

    @Test func noSleepMarkerDropsMainSleepAndKeepsNaps() {
        let night = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 5, 2), nights: 1, hours: 7)
        let nap = SleepEpisode(fragments: [DateInterval(start: clock.date(2026, 5, 2, 14), end: clock.date(2026, 5, 2, 15))],
                               quality: .manual, origins: [.typed])
        let day = DayAssigner.days(from: night + [nap], noSleepDays: [clock.date(2026, 5, 2, 9)],
                                   firstDay: clock.day(2026, 5, 2), lastDay: clock.day(2026, 5, 2),
                                   calendar: clock.calendar)[0]
        #expect(day.noSleepMarked)
        #expect(day.mainSleep.isEmpty)
        #expect(day.naps.count == 1)
        #expect(day.hasNightData)
    }

    @Test func noSleepNightIsNotFilledAndCountsInTheLedger() {
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 5, 1), nights: 14, hours: 8, skipping: [9])
        let markedDay = clock.day(2026, 5, 10)
        let days = DayAssigner.days(from: episodes, noSleepDays: [markedDay], firstDay: clock.day(2026, 5, 1),
                                    lastDay: clock.day(2026, 5, 14), calendar: clock.calendar)
        let input = SleepHistory.modelInput(days: days, schedule: .default, sleepNeedHours: 8, acrophaseHours: 16.8,
                                            calendar: clock.calendar)
        let sleepOnMarkedNight = IntervalMath.overlapDuration(
            DateInterval(start: clock.date(2026, 5, 9, 18), end: clock.date(2026, 5, 10, 12)), input.sleep)
        #expect(sleepOnMarkedNight == 0)
        #expect(input.lowConfidence.isEmpty)

        let ledger = DebtLedger.compute(days: days, today: clock.day(2026, 5, 14), sleepNeedHours: 8,
                                        calendar: clock.calendar)
        #expect(ledger.balanceHours == 8)
        #expect(ledger.confidence == .normal)
    }

    @Test func allNighterLowersTheNextDayComparedWithAGap() {
        let episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 5, 1), nights: 20, hours: 8, skipping: [19])
        let forecaster = EnergyForecaster(calendar: clock.calendar)
        let lastDay = clock.day(2026, 5, 20)
        let gap = forecaster.forecast(episodes: episodes, for: lastDay)
        let allNighter = forecaster.forecast(episodes: episodes, noSleepDays: [lastDay], for: lastDay)
        #expect(allNighter.todayPercent < gap.todayPercent - 0.1)
        #expect(gap.confidence == .low)
        #expect(allNighter.confidence == .normal)
    }

    // MARK: Rule 8: a day with only naps

    @Test func napOnlyDayFillsTheNightAndKeepsTheNap() {
        var episodes = clock.nightlyEpisodes(firstWakeDay: clock.day(2026, 5, 1), nights: 14, hours: 8, skipping: [9])
        let nap = DateInterval(start: clock.date(2026, 5, 10, 14), end: clock.date(2026, 5, 10, 15))
        episodes.append(SleepEpisode(fragments: [nap], quality: .manual, origins: [.typed]))
        let days = DayAssigner.days(from: episodes, firstDay: clock.day(2026, 5, 1), lastDay: clock.day(2026, 5, 14),
                                    calendar: clock.calendar)
        let napDay = days.first { $0.day == clock.day(2026, 5, 10) }!
        #expect(napDay.hasData)
        #expect(!napDay.hasNightData)

        let input = SleepHistory.modelInput(days: days, schedule: .default, sleepNeedHours: 8, acrophaseHours: 16.8,
                                            calendar: clock.calendar)
        let filledNight = DateInterval(start: clock.date(2026, 5, 9, 23), end: clock.date(2026, 5, 10, 7))
        #expect(IntervalMath.overlapDuration(filledNight, input.sleep) == .hours(8))
        #expect(IntervalMath.overlapDuration(nap, input.sleep) == .hours(1))
        // Low confidence lasts through the nap until the next recorded night begins.
        #expect(input.lowConfidence == [DateInterval(start: filledNight.start, end: clock.date(2026, 5, 10, 23))])

        let ledger = DebtLedger.compute(days: days, today: clock.day(2026, 5, 14), sleepNeedHours: 8,
                                        calendar: clock.calendar)
        #expect(ledger.entries.first { $0.day == napDay.day }?.sleepHours == nil)
        #expect(ledger.balanceHours == 0)
        #expect(ledger.confidence == .low)
    }

    // MARK: Section 3.1: motion suggestions

    private func records(_ pairs: [(Date, Bool)]) -> [MotionRecord] {
        pairs.map { MotionRecord(start: $0.0, isStill: $0.1) }
    }

    private var morning: Date { clock.date(2026, 5, 2, 12) }

    @Test func suggestsTheOvernightStillStretch() {
        let history = records([(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 1, 23, 40), true),
                               (clock.date(2026, 5, 2, 7, 10), false)])
        let suggestion = NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: history,
                                                   now: morning, calendar: clock.calendar)
        #expect(suggestion == DateInterval(start: clock.date(2026, 5, 1, 23, 40), end: clock.date(2026, 5, 2, 7, 10)))
    }

    @Test func bridgesBriefMovementButNotLongMovement() {
        let brief = records([(clock.date(2026, 5, 1, 23), true), (clock.date(2026, 5, 2, 3), false),
                             (clock.date(2026, 5, 2, 3, 10), true), (clock.date(2026, 5, 2, 7), false)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: brief, now: morning,
                                          calendar: clock.calendar)
                == DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7)))

        // 20 min of movement splits the night; the longer 4 h part is suggested.
        let long = records([(clock.date(2026, 5, 1, 23), true), (clock.date(2026, 5, 2, 3), false),
                            (clock.date(2026, 5, 2, 3, 20), true), (clock.date(2026, 5, 2, 7), false)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: long, now: morning,
                                          calendar: clock.calendar)
                == DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 3)))
    }

    @Test func rejectsShortAndDaytimeStretches() {
        let short = records([(clock.date(2026, 5, 2, 1), true), (clock.date(2026, 5, 2, 3, 59), false)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: short, now: morning,
                                          calendar: clock.calendar) == nil)
        // A phone left on a desk all evening: long enough, but centred at 20:00.
        let desk = records([(clock.date(2026, 5, 1, 18), true), (clock.date(2026, 5, 1, 22), false)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: desk, now: morning,
                                          calendar: clock.calendar) == nil)
    }

    @Test func clipsToTheSearchWindowAndToNow() {
        let history = records([(clock.date(2026, 5, 1, 15), true), (clock.date(2026, 5, 2, 9), false)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: history, now: morning,
                                          calendar: clock.calendar)
                == DateInterval(start: clock.date(2026, 5, 1, 18), end: clock.date(2026, 5, 2, 9)))

        let ongoing = records([(clock.date(2026, 5, 1, 23), true)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: ongoing,
                                          now: clock.date(2026, 5, 2, 6), calendar: clock.calendar)
                == DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 6)))
    }

    @Test func picksTheLongestQualifyingStretch() {
        let history = records([(clock.date(2026, 5, 1, 21), true), (clock.date(2026, 5, 2, 0, 30), false),
                               (clock.date(2026, 5, 2, 1, 30), true), (clock.date(2026, 5, 2, 8), false)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 5, 2), records: history, now: morning,
                                          calendar: clock.calendar)
                == DateInterval(start: clock.date(2026, 5, 2, 1, 30), end: clock.date(2026, 5, 2, 8)))
    }

    @Test func dstSpringForwardStretchIsMeasuredInRealTime() {
        // 2026-03-08 02:00 EST jumps to 03:00 EDT: 23:30 to 02:20 local is only 1 h 50 min of real time.
        let history = records([(clock.date(2026, 3, 7, 23, 30), true), (clock.date(2026, 3, 8, 3, 20), false)])
        #expect(NightSuggester.suggestion(forNightEndingOn: clock.day(2026, 3, 8), records: history,
                                          now: clock.date(2026, 3, 8, 12), calendar: clock.calendar) == nil)
    }
}
