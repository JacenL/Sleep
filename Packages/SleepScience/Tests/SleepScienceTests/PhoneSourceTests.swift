import Foundation
import Testing
@testable import SleepScience

/// SCIENCE.md section 3 rules 5a, 7 and 8, and the automatic tracking convention of section 3.1.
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
                        source: "motion", origin: .motionDetected),
        ]
        let episodes = EpisodeMerger.episodes(from: samples)
        #expect(episodes.count == 1)
        // HealthKit in-bed still fills the time the phone source does not cover, joined into one episode.
        #expect(episodes[0].span == DateInterval(start: clock.date(2026, 5, 1, 22), end: clock.date(2026, 5, 2, 8)))
        #expect(episodes[0].origins == [.healthKit, .motionDetected])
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

    // MARK: Section 3.1: ranking, allowance and detected markers

    @Test func automationOutranksMotionDetectedWhichOutranksHealthKitInBed() {
        let samples = [
            SleepSample(start: clock.date(2026, 5, 1, 22), end: clock.date(2026, 5, 2, 8), kind: .inBed, source: "other"),
            SleepSample(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7), kind: .inBed,
                        source: "motion", origin: .motionDetected),
            SleepSample(start: clock.date(2026, 5, 2, 0), end: clock.date(2026, 5, 2, 6), kind: .inBed,
                        source: "shortcut", origin: .automation),
        ]
        let episode = EpisodeMerger.episodes(from: samples)[0]
        #expect(episode.asleepDuration == .hours(10))
        #expect(episode.origins == [.healthKit, .motionDetected, .automation])
    }

    @Test func fallAsleepAllowanceTrimsOnlyPhoneSources() {
        let samples = [
            SleepSample(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7), kind: .inBed,
                        source: "motion", origin: .motionDetected),
            SleepSample(start: clock.date(2026, 5, 2, 23), end: clock.date(2026, 5, 3, 7), kind: .asleep, source: "me",
                        origin: .typed),
        ]
        let episodes = EpisodeMerger.episodes(from: samples, fallAsleepAllowance: .minutes(20))
        #expect(episodes[0].start == clock.date(2026, 5, 1, 23, 20))
        #expect(episodes[1].start == clock.date(2026, 5, 2, 23))
    }

    @Test func detectedNoSleepReplacesHealthKitInBedButNotAsleep() {
        func night(_ kind: SleepSample.Kind) -> [SleepEpisode] {
            EpisodeMerger.episodes(from: [SleepSample(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7),
                                                      kind: kind, source: "other")])
        }
        let marked = clock.day(2026, 5, 2)
        let overInBed = DayAssigner.days(from: night(.inBed), detectedNoSleepDays: [marked], firstDay: marked,
                                         lastDay: marked, calendar: clock.calendar)[0]
        #expect(overInBed.noSleepDetected && overInBed.mainSleep.isEmpty)
        let overAsleep = DayAssigner.days(from: night(.asleep), detectedNoSleepDays: [marked], firstDay: marked,
                                          lastDay: marked, calendar: clock.calendar)[0]
        #expect(!overAsleep.noSleepMarked && overAsleep.mainSleep.count == 1)
    }

    @Test func detectionAppliesOnlyWithoutHigherRankedNightData() {
        let day = clock.day(2026, 5, 2)
        let inBed = EpisodeMerger.episodes(from: [SleepSample(start: clock.date(2026, 5, 1, 23),
                                                              end: clock.date(2026, 5, 2, 7), kind: .inBed, source: "x")])
        let typed = EpisodeMerger.episodes(from: [SleepSample(start: clock.date(2026, 5, 1, 23),
                                                              end: clock.date(2026, 5, 2, 7), kind: .asleep, source: "me",
                                                              origin: .typed)])
        #expect(NightDetector.needsDetection(SleepDay(day: day)))
        #expect(NightDetector.needsDetection(SleepDay(day: day, mainSleep: inBed)))
        #expect(!NightDetector.needsDetection(SleepDay(day: day, mainSleep: typed)))
        #expect(!NightDetector.needsDetection(SleepDay(day: day, noSleepMarked: true)))
    }

    @Test func shortEntriesReplaceOnlyTheNightTheyOverlap() {
        let night = DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7))
        func entered(_ start: Date, minutes: Double, _ origin: SleepSample.Origin = .typed) -> SleepEpisode {
            SleepEpisode(fragments: [DateInterval(start: start, duration: minutes * 60)], quality: .manual, origins: [origin])
        }
        let evening = clock.date(2026, 5, 2, 20, 30)
        for origin in [SleepSample.Origin.typed, .automation] {
            let short = entered(evening, minutes: 179, origin)
            #expect(NightDetector.isShortEntry(short))
            #expect(!NightDetector.replaces(short, typed: short.fragments, night: night))
            #expect(NightDetector.needsDetection(SleepDay(day: clock.day(2026, 5, 2), mainSleep: [short])))
            let long = entered(evening, minutes: 180, origin)
            #expect(!NightDetector.isShortEntry(long))
            #expect(NightDetector.replaces(long, typed: [], night: night))
            #expect(!NightDetector.needsDetection(SleepDay(day: clock.day(2026, 5, 2), mainSleep: [short, long])))
        }
        // Touching is not overlapping.
        let after = entered(night.end, minutes: 60)
        #expect(!NightDetector.replaces(after, typed: after.fragments, night: night))
        let across = entered(night.end.addingTimeInterval(-60), minutes: 60)
        #expect(NightDetector.replaces(across, typed: across.fragments, night: night))
        // The same times from two taps may be a mistake, also when they join something typed outside the night.
        #expect(!NightDetector.replaces(across, typed: [], night: night))
        let joined = SleepEpisode(fragments: across.fragments + [DateInterval(start: across.end.addingTimeInterval(600), duration: 600)],
                                  quality: .estimated, origins: [.typed, .automation])
        #expect(!NightDetector.replaces(joined, typed: [joined.fragments[1]], night: night))
        #expect(NightDetector.replaces(joined, typed: [joined.fragments[0]], night: night))
        // Sleep from a wearable outranks motion however short it is.
        let worn = entered(evening, minutes: 40, .healthKit)
        #expect(!NightDetector.isShortEntry(worn))
    }

    // MARK: Section 3.1: detection rule

    private func records(_ pairs: [(Date, Bool)]) -> [MotionRecord] {
        pairs.map { MotionRecord(start: $0.0, isStill: $0.1) }
    }

    private var afternoon: Date { clock.date(2026, 5, 2, 15) }
    private var night: Date { clock.day(2026, 5, 2) }

    private func detect(_ activity: [MotionRecord], steps: [StepSlice] = [], now: Date? = nil) -> NightDetection {
        NightDetector.detect(nightEndingOn: night, activity: activity, steps: steps,
                             habitualWake: ClockTime(hour: 7, minute: 0), now: now ?? afternoon, calendar: clock.calendar)
    }

    @Test func outcomeCandidateIsLoggedAsANight() {
        let history = records([(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 1, 23, 40), true),
                               (clock.date(2026, 5, 2, 7, 10), false)])
        #expect(detect(history) == .night(DateInterval(start: clock.date(2026, 5, 1, 23, 40),
                                                       end: clock.date(2026, 5, 2, 7, 10))))
    }

    @Test func outcomeFullCoverageWithoutCandidateIsNoSleep() {
        // Moving all night, with only short still spells.
        var pairs: [(Date, Bool)] = [(clock.date(2026, 5, 1, 17), false)]
        var t = clock.date(2026, 5, 1, 19)
        while t < clock.date(2026, 5, 2, 13) {
            pairs.append((t, true))
            pairs.append((t.addingTimeInterval(.minutes(40)), false))
            t = t.addingTimeInterval(.hours(1))
        }
        #expect(detect(records(pairs)) == .noSleep(provisional: false))
    }

    @Test func outcomeMissingOrSparseHistoryIsNeverNoSleep() {
        #expect(detect([]) == .undecided)
        // History starts at 05:00: 9 of 20 hours covered.
        #expect(detect(records([(clock.date(2026, 5, 2, 5), false)])) == .undecided)
        // 90% coverage is enough: history from 20:00 covers 18 of 20 hours.
        #expect(detect(records([(clock.date(2026, 5, 1, 20), false)])) == .noSleep(provisional: false))
        #expect(detect(records([(clock.date(2026, 5, 1, 20, 5), false)])) == .undecided)
    }

    @Test func bridgesBriefMovementButNotLongMovement() {
        let brief = records([(clock.date(2026, 5, 1, 23), true), (clock.date(2026, 5, 2, 3), false),
                             (clock.date(2026, 5, 2, 3, 10), true), (clock.date(2026, 5, 2, 7), false)])
        #expect(detect(brief) == .night(DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7))))
        // 20 min of movement splits the night; the longer 4 h part is taken.
        let long = records([(clock.date(2026, 5, 1, 23), true), (clock.date(2026, 5, 2, 3), false),
                            (clock.date(2026, 5, 2, 3, 20), true), (clock.date(2026, 5, 2, 7), false)])
        #expect(detect(long) == .night(DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 3))))
    }

    @Test func eveningPickupsDoNotRunOnIntoTheNight() {
        // On a table from 18:00, picked up for 5 min every half hour until bed at 23:30; the same again after 07:00.
        var pairs: [(Date, Bool)] = [(clock.date(2026, 5, 1, 17), false)]
        func pickups(from start: Date, to end: Date) {
            var t = start
            while t < end {
                pairs.append((t, false))
                pairs.append((t.addingTimeInterval(.minutes(5)), true))
                t = t.addingTimeInterval(.minutes(30))
            }
        }
        pickups(from: clock.date(2026, 5, 1, 18), to: clock.date(2026, 5, 1, 23, 30))
        pairs.append((clock.date(2026, 5, 1, 23, 25), false))
        pairs.append((clock.date(2026, 5, 1, 23, 30), true))
        pickups(from: clock.date(2026, 5, 2, 7), to: clock.date(2026, 5, 2, 14))
        #expect(detect(records(pairs)) == .night(DateInterval(start: clock.date(2026, 5, 1, 23, 30),
                                                              end: clock.date(2026, 5, 2, 7))))
    }

    @Test func briefNudgesDoNotCutANightIntoPieces() {
        // Moved for 20 s every 25 min. No still piece reaches 30 min, so the first rule found no night.
        var pairs: [(Date, Bool)] = [(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 1, 23), true)]
        var t = clock.date(2026, 5, 1, 23, 25)
        while t < clock.date(2026, 5, 2, 7) {
            pairs += [(t, false), (t.addingTimeInterval(20), true)]
            t = t.addingTimeInterval(.minutes(25))
        }
        pairs.append((clock.date(2026, 5, 2, 7), false))
        #expect(detect(records(pairs)) == .night(DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7))))
    }

    /// Core Motion records with no flag at all (SCIENCE.md 3.1).
    @Test func onlyLongUnclassifiedRecordsWithoutStepsCountAsStill() {
        let slept = DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7))
        func history(minutes: Double) -> [MotionRecord] {
            [MotionRecord(start: clock.date(2026, 5, 1, 17), state: .moving), MotionRecord(start: slept.start, state: .still),
             MotionRecord(start: clock.date(2026, 5, 2, 2), state: .unclassified),
             MotionRecord(start: clock.date(2026, 5, 2, 2).addingTimeInterval(.minutes(minutes)), state: .still),
             MotionRecord(start: slept.end, state: .moving)]
        }
        #expect(detect(history(minutes: 120)) == .night(slept))
        let walk = [StepSlice(interval: DateInterval(start: clock.date(2026, 5, 2, 3), duration: .minutes(5)), steps: 30)]
        // One walk inside the record is movement, and no more than that. Here it is short enough to bridge.
        #expect(detect(history(minutes: 120), steps: walk) == .night(slept))
        // Steps all through it leave no quiet stretch, so it is two hours of movement and the longer side is kept.
        let pacing = (0..<12).map { i in
            StepSlice(interval: DateInterval(start: clock.date(2026, 5, 2, 2).addingTimeInterval(.minutes(10 * Double(i))),
                                             duration: .minutes(5)), steps: 30)
        }
        let shorter = history(minutes: 115)
        #expect(detect(shorter, steps: pacing) == .night(DateInterval(start: clock.date(2026, 5, 2, 3, 55), end: slept.end)))

        // In the hand all night: unclassified records that keep changing are movement, and still mean no sleep.
        var held = [MotionRecord(start: clock.date(2026, 5, 1, 17), state: .moving)]
        var t = clock.date(2026, 5, 1, 18)
        while t < clock.date(2026, 5, 2, 14) {
            held += [MotionRecord(start: t, state: .unclassified), MotionRecord(start: t.addingTimeInterval(.minutes(9)), state: .still)]
            t = t.addingTimeInterval(.minutes(10))
        }
        #expect(detect(held) == .noSleep(provisional: false))
    }

    /// The exact solution against counting every second.
    @Test func smoothingMatchesADirectCount() {
        let bounds = DateInterval(start: clock.date(2026, 5, 1, 23), duration: 3600)
        func span(_ from: Double, _ to: Double) -> DateInterval {
            DateInterval(start: bounds.start.addingTimeInterval(from), end: bounds.start.addingTimeInterval(to))
        }
        let spans = [span(0, 90), span(200, 700), span(720, 1300), span(1500, 1600), span(1700, 1790), span(1810, 2400), span(3000, 3600)]
        let result = IntervalMath.majority(of: spans, within: bounds, window: 300)
        func inside(_ t: Double, _ set: [DateInterval]) -> Bool {
            let date = bounds.start.addingTimeInterval(t)
            return set.contains { $0.start <= date && date < $0.end }
        }
        var wrong = 0
        for second in 0..<3600 {
            let t = Double(second) + 0.5
            let window = stride(from: max(0, t - 150) + 0.5, to: min(3600, t + 150), by: 1)
            let share = Double(window.filter { inside($0, spans) }.count) / Double(Array(window).count)
            // Skip ties, where counting whole seconds cannot decide.
            if abs(share - 0.5) > 0.01, (share > 0.5) != inside(t, result) { wrong += 1 }
        }
        #expect(wrong == 0)
        // A long run keeps its exact edges.
        #expect(IntervalMath.majority(of: [span(600, 2400)], within: bounds, window: 300) == [span(600, 2400)])
    }

    @Test func aLoggedBedtimeOnlyMovesTheStartLater() {
        let found = DateInterval(start: clock.date(2026, 5, 2, 0, 20), end: clock.date(2026, 5, 2, 8))
        func bounded(_ tap: Date) -> DateInterval? {
            NightDetector.night(found, notBefore: tap, nightEndingOn: night, calendar: clock.calendar)
        }
        #expect(bounded(clock.date(2026, 5, 2, 2)) == DateInterval(start: clock.date(2026, 5, 2, 2), end: found.end))
        #expect(bounded(clock.date(2026, 5, 1, 23)) == found)
        #expect(bounded(clock.date(2026, 5, 2, 7, 30)) == nil)
        #expect(bounded(clock.date(2026, 5, 2, 9)) == nil)
        #expect(bounded(clock.date(2026, 5, 1, 12)) == nil)
    }

    private func afterUse(_ found: DateInterval, _ uses: [Date], usual: ClockTime?) -> Date {
        let result = NightDetector.night(found, afterAppUse: uses, usualBedtime: usual, nightEndingOn: night, calendar: clock.calendar)
        #expect(result.end == found.end)
        return result.start
    }

    @Test func eveningAppUseMovesTheStartToTheLastOne() {
        // Phone still from 21:30 beside a laptop, and a usual bedtime of 23:00.
        let found = DateInterval(start: clock.date(2026, 5, 1, 21, 30), end: clock.date(2026, 5, 2, 6))
        let late = ClockTime(hour: 23, minute: 0)
        let opened = clock.date(2026, 5, 1, 23, 15), left = clock.date(2026, 5, 1, 23, 25)
        #expect(afterUse(found, [left, opened], usual: late) == left)
        // Uses before the night, and opening the app after waking, change nothing.
        #expect(afterUse(found, [clock.date(2026, 5, 1, 20), clock.date(2026, 5, 2, 6, 5)], usual: late) == found.start)
        #expect(afterUse(found, [], usual: late) == found.start)
        // A usual bedtime after midnight belongs to the day the night ends on.
        #expect(afterUse(found, [clock.date(2026, 5, 2, 1)], usual: ClockTime(hour: 0, minute: 30)) == clock.date(2026, 5, 2, 1))
    }

    @Test func checkingTheAppAtNightKeepsTheSleepBeforeIt() {
        let found = DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 8))
        let usual = ClockTime(hour: 23, minute: 0)
        #expect(afterUse(found, [clock.date(2026, 5, 2, 4)], usual: usual) == found.start)
        #expect(afterUse(found, [clock.date(2026, 5, 1, 23, 20), clock.date(2026, 5, 2, 4)], usual: usual) == clock.date(2026, 5, 1, 23, 20))
        // The app left on screen all night logs only its two ends.
        #expect(afterUse(found, [clock.date(2026, 5, 1, 23, 5), clock.date(2026, 5, 2, 7, 55)], usual: usual) == clock.date(2026, 5, 1, 23, 5))
    }

    @Test func withoutAUsualBedtimeOnlyUseNearTheStartCounts() {
        let found = DateInterval(start: clock.date(2026, 5, 1, 21, 30), end: clock.date(2026, 5, 2, 6))
        #expect(afterUse(found, [clock.date(2026, 5, 1, 23, 15)], usual: nil) == found.start)
        #expect(afterUse(found, [clock.date(2026, 5, 1, 22, 15), clock.date(2026, 5, 1, 23, 5)], usual: nil) == clock.date(2026, 5, 1, 23, 5))
        // Never so late that less than the shortest night is left.
        let short = DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 0, 15))
        #expect(afterUse(short, [clock.date(2026, 5, 1, 23, 30)], usual: nil) == short.start)
    }

    @Test func aStillSpellUnderWayKeepsTheNightOpen() {
        // Picked up 06:50–07:00, then put down again: at 07:20 the user may have gone back to sleep.
        let history = records([(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 1, 23), true),
                               (clock.date(2026, 5, 2, 6, 50), false), (clock.date(2026, 5, 2, 7), true)])
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 20)) == .undecided)
    }

    @Test func stepsBreakAStillStretch() {
        let still = records([(clock.date(2026, 5, 1, 23), true), (clock.date(2026, 5, 2, 7), false)])
        // 30 min of walking at 02:00, while the activity record still says stationary.
        let walk = (0..<6).map { i in
            StepSlice(interval: DateInterval(start: clock.date(2026, 5, 2, 2).addingTimeInterval(.minutes(5 * Double(i))),
                                             duration: .minutes(5)), steps: 40)
        }
        #expect(detect(still, steps: walk) == .night(DateInterval(start: clock.date(2026, 5, 2, 2, 30),
                                                                  end: clock.date(2026, 5, 2, 7))))
        // Slices with zero steps are not movement.
        let quiet = walk.map { StepSlice(interval: $0.interval, steps: 0) }
        #expect(detect(still, steps: quiet) == .night(DateInterval(start: clock.date(2026, 5, 1, 23),
                                                                   end: clock.date(2026, 5, 2, 7))))
    }

    @Test func oneHourMinimumAndOvernightMidpoint() {
        #expect(detect(records([(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 2, 1), true),
                                (clock.date(2026, 5, 2, 2), false)]))
                == .night(DateInterval(start: clock.date(2026, 5, 2, 1), end: clock.date(2026, 5, 2, 2))))
        // A phone on a desk all evening: long enough, but centred at 20:00; the rest of the night is movement.
        #expect(detect(records([(clock.date(2026, 5, 1, 17), true), (clock.date(2026, 5, 1, 22), false)]))
                == .noSleep(provisional: false))
    }

    @Test func aNightIsLoggedOnlyAfterFifteenMinutesOfMovement() {
        let history = records([(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 1, 23), true),
                               (clock.date(2026, 5, 2, 7), false)])
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 10)) == .undecided)
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 15))
                == .night(DateInterval(start: clock.date(2026, 5, 1, 23), end: clock.date(2026, 5, 2, 7))))
        // Still asleep: the stretch is ongoing, so no conclusion yet, and certainly not "no sleep".
        #expect(detect(records([(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 1, 23), true)]),
                       now: clock.date(2026, 5, 2, 9, 30)) == .undecided)
    }

    @Test func discardedStillBlocksAreNotWakeEvidence() {
        let start = clock.date(2026, 5, 1, 23)
        let end = clock.date(2026, 5, 2, 7)
        let history = records([(start, true), (end, false), (clock.date(2026, 5, 2, 7, 5), true),
                               (clock.date(2026, 5, 2, 7, 25), false)])
        // The 20-minute still block is too short to keep. The two walks on
        // either side of it do not form 15 consecutive minutes of movement.
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 39)) == .undecided)
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 40)) == .night(DateInterval(start: start, end: end)))
    }

    @Test func aLongerUnfinishedNightCannotBeReplacedByAnEarlierShorterStretch() {
        let start = clock.date(2026, 5, 2, 1)
        let end = clock.date(2026, 5, 2, 7)
        let history = records([(clock.date(2026, 5, 1, 22), true), (clock.date(2026, 5, 2, 0), false),
                               (start, true), (end, false)])
        #expect(detect(history, now: clock.date(2026, 5, 2, 6)) == .undecided)
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 14)) == .undecided)
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 15)) == .night(DateInterval(start: start, end: end)))
    }

    @Test func stationaryExceptionRequiresCompleteCoverage() {
        let start = clock.date(2026, 5, 2, 3)
        let span = DateInterval(start: start, duration: DisplayConventions.stepSliceLength)
        let step = StepSlice(interval: span, steps: 1)
        let still = MotionRecord(start: start, state: .still)
        let middle = start.addingTimeInterval(60)
        func kept(_ history: [MotionRecord], through: Date? = nil) -> Bool {
            NightDetector.walkingIntervals([step], activity: history, through: through ?? span.end) == [span]
        }
        #expect(kept([]))
        #expect(kept([MotionRecord(start: middle, state: .still)]))
        #expect(kept([still], through: middle))
        for state in [MotionRecord.State.moving, .unknown, .unclassified] {
            #expect(kept([still, MotionRecord(start: middle, state: state)]))
        }
        #expect(!kept([still, MotionRecord(start: middle, state: .still), MotionRecord(start: span.end, state: .moving)]))
        let partial = StepSlice(interval: DateInterval(start: start, end: middle), steps: 1)
        #expect(NightDetector.walkingIntervals([partial], activity: [still], through: span.end) == [partial.interval])
    }

    @Test func stepsCanConfirmMovementDuringUnknownButCannotSupplyCoverage() {
        let start = clock.date(2026, 5, 1, 23)
        let end = clock.date(2026, 5, 2, 7)
        let history = [MotionRecord(start: start, state: .still), MotionRecord(start: end, state: .unknown)]
        let walk = (0..<3).map { i in
            StepSlice(interval: DateInterval(start: end.addingTimeInterval(Double(i) * 300), duration: 300), steps: 1)
        }
        #expect(detect(history, steps: walk, now: clock.date(2026, 5, 2, 7, 14)) == .undecided)
        #expect(detect(history, steps: walk, now: clock.date(2026, 5, 2, 7, 15)) == .night(DateInterval(start: start, end: end)))
        let gap = [MotionRecord(start: clock.date(2026, 5, 1, 18), state: .moving),
                   MotionRecord(start: end, state: .unknown),
                   MotionRecord(start: clock.date(2026, 5, 2, 9, 5), state: .moving)]
        #expect(detect(gap, steps: walk) == .undecided)
    }

    @Test func provisionalNoSleepIsReplacedByALateStretch() {
        // Moving all night; the phone is put down at 09:10 and picked up at 10:20. Habitual wake 07:00, so "no sleep"
        // is provisional from 09:00.
        let history = records([(clock.date(2026, 5, 1, 17), false), (clock.date(2026, 5, 2, 9, 10), true),
                               (clock.date(2026, 5, 2, 10, 20), false)])
        #expect(detect(history, now: clock.date(2026, 5, 2, 8, 59)) == .undecided)
        #expect(detect(history, now: clock.date(2026, 5, 2, 9, 15)) == .noSleep(provisional: true))
        #expect(detect(history, now: clock.date(2026, 5, 2, 10, 40))
                == .night(DateInterval(start: clock.date(2026, 5, 2, 9, 10), end: clock.date(2026, 5, 2, 10, 20))))
    }

    @Test func dstSpringForwardStretchIsMeasuredInRealTime() {
        // 2026-03-08 02:00 EST jumps to 03:00 EDT: 01:30 to 03:20 local is only 50 min of real time.
        let history = records([(clock.date(2026, 3, 7, 17), false), (clock.date(2026, 3, 8, 1, 30), true),
                               (clock.date(2026, 3, 8, 3, 20), false)])
        let result = NightDetector.detect(nightEndingOn: clock.day(2026, 3, 8), activity: history, steps: [],
                                          habitualWake: ClockTime(hour: 7, minute: 0),
                                          now: clock.date(2026, 3, 8, 15), calendar: clock.calendar)
        #expect(result == .noSleep(provisional: false))
    }
}

extension PhoneSourceTests {
    @Test func unknownCannotSupplyANightOrAnAllNighter() {
        let unknown = MotionRecord(start: clock.date(2026, 5, 1, 18), state: .unknown)
        #expect(detect([unknown]) == .undecided)
        let moving = MotionRecord(start: clock.date(2026, 5, 1, 18), state: .moving)
        let gap = MotionRecord(start: clock.date(2026, 5, 1, 23), state: .unknown)
        let morning = MotionRecord(start: clock.date(2026, 5, 2, 7), state: .moving)
        #expect(detect([moving, gap, morning]) == .undecided)
    }

    @Test func unknownAtEitherEdgeCannotExtendTheNight() {
        let start = clock.date(2026, 5, 1, 23)
        let end = clock.date(2026, 5, 2, 7)
        let history = [
            MotionRecord(start: clock.date(2026, 5, 1, 18), state: .unknown),
            MotionRecord(start: start, state: .still),
            MotionRecord(start: end, state: .unknown)
        ]
        #expect(detect(history) == .night(DateInterval(start: start, end: end)))
    }

    @Test func smoothingCannotExtendSleepIntoUnknownWindowEdges() throws {
        let window = try #require(NightDetector.window(forNightEndingOn: night, calendar: clock.calendar))
        let start = window.start.addingTimeInterval(60)
        let end = window.end.addingTimeInterval(-60)
        // At the search edges a clipped five-minute vote can hide a minute of missing data.
        let history = [MotionRecord(start: window.start, state: .unknown),
                       MotionRecord(start: start, state: .still),
                       MotionRecord(start: end, state: .unknown)]
        #expect(detect(history) == .night(DateInterval(start: start, end: end)))
    }

    @Test func enclosedUnknownKeepsContinuityUnlessStepsConflict() {
        let start = clock.date(2026, 5, 1, 23)
        let end = clock.date(2026, 5, 2, 7)
        let gap = clock.date(2026, 5, 2, 2)
        let resumed = clock.date(2026, 5, 2, 2, 30)
        let history = [
            MotionRecord(start: start, state: .still),
            MotionRecord(start: gap, state: .unknown),
            MotionRecord(start: gap.addingTimeInterval(60), state: .unknown),
            MotionRecord(start: resumed, state: .still),
            MotionRecord(start: end, state: .moving)
        ]
        #expect(detect(history) == .night(DateInterval(start: start, end: end)))
        let walk = StepSlice(interval: DateInterval(start: gap, duration: 300), steps: 10)
        #expect(detect(history, steps: [walk]) == .night(DateInterval(start: resumed, end: end)))
    }

    @Test func unknownCannotContributeToNinetyPercentCoverage() {
        let move = MotionRecord(start: clock.date(2026, 5, 1, 18), state: .moving)
        let gap = MotionRecord(start: clock.date(2026, 5, 2, 2), state: .unknown)
        let resume = MotionRecord(start: clock.date(2026, 5, 2, 4), state: .moving)
        #expect(detect([move, gap, resume]) == .noSleep(provisional: false))
        let late = MotionRecord(start: resume.start.addingTimeInterval(60), state: .moving)
        #expect(detect([move, gap, late]) == .undecided)
    }
}

extension PhoneSourceTests {
    @Test func tinyStationaryEdgesCannotTurnAnUnknownNightIntoSleep() {
        let history = [
            MotionRecord(start: clock.date(2026, 5, 1, 23), state: .still),
            MotionRecord(start: clock.date(2026, 5, 1, 23, 5), state: .unknown),
            MotionRecord(start: clock.date(2026, 5, 2, 6, 55), state: .still),
            MotionRecord(start: clock.date(2026, 5, 2, 7), state: .moving)
        ]
        #expect(detect(history) == .undecided)
    }

    @Test func unknownAfterStillnessCannotEndAnOngoingNightEarly() {
        let start = clock.date(2026, 5, 1, 23)
        let end = clock.date(2026, 5, 2, 7)
        let history = [
            MotionRecord(start: start, state: .still),
            MotionRecord(start: end, state: .unknown),
            MotionRecord(start: clock.date(2026, 5, 2, 8), state: .moving)
        ]
        #expect(detect(history, now: clock.date(2026, 5, 2, 7, 30)) == .undecided)
        #expect(detect(history, now: clock.date(2026, 5, 2, 8, 15)) == .night(DateInterval(start: start, end: end)))
    }
}
