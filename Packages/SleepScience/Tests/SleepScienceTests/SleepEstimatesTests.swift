import Foundation
import Testing
@testable import SleepScience

/// The estimate that bridges what the phone records (time in bed) and what the models and the
/// sleep need are about (time asleep): Boulos et al. 2019's pooled sleep efficiency.
/// See SCIENCE.md sections 1.1 and 3.2. The estimate is off by default, so the first tests here
/// are about it changing nothing until the owner switches it on.
@Suite struct SleepEstimatesTests {
    let clock = TestClock(timeZone: "America/New_York")
    let off = SleepEstimates.off
    let on = SleepEstimates.live

    func night(_ from: (Int, Int), to: (Int, Int), quality: SleepEpisode.Quality = .estimated) -> SleepEpisode {
        let start = clock.date(2031, 5, 1, from.0, from.1)
        var end = clock.date(2031, 5, 1, to.0, to.1)
        if end <= start { end = clock.date(2031, 5, 2, to.0, to.1) }
        return SleepEpisode(fragments: [DateInterval(start: start, end: end)], quality: quality,
                            origins: [.motionDetected])
    }

    // MARK: It is off until the owner decides

    /// `off` must stay inert: every research tool and McCauley's model rely on it.
    @Test func theEstimateDoesNothingWhenOff() {
        #expect(SleepEstimates.off.applyEfficiency == false)
        #expect(SleepEstimates.off.fillUnknownWithObserved == false)
        #expect(SleepEstimates.live.applyEfficiency)
        #expect(SleepEstimates.live.fillUnknownWithObserved)
        let episode = night((23, 0), to: (7, 0))
        #expect(off.asleepMainSleep(episode) == episode)
        #expect(off.asleep(inBed: episode.span) == episode.span)
    }

    @Test func theLedgerIsUnchangedWhileItIsOff() {
        let day = SleepDay(day: clock.day(2031, 5, 2), mainSleep: [night((23, 0), to: (7, 0))])
        #expect(off.asleepSeconds(of: day) == day.totalSleep)
    }

    // MARK: The published value

    /// Boulos 2019 Table 2, whole sample: 85.7% of time in bed, with a 95% CI of 84.8-86.6.
    @Test func theEfficiencyIsThePooledValue() {
        #expect(SleepEstimates.off.efficiency == 0.857)
        #expect(SleepEstimates.efficiencyInterval.contains(0.857))
        #expect(SleepEstimates.efficiencyYoungAdults == 0.890)
        // Table 3's onset latency and Table 2's wake after onset reach almost the same ratio over
        // an eight-hour night, which is why one factor is enough (SCIENCE.md 3.2).
        let viaComponents = (8 * 3600 - SleepEstimates.onsetLatency - SleepEstimates.wakeAfterOnset) / (8 * 3600)
        #expect(abs(viaComponents - 0.857) < 0.012)
    }

    /// Eight hours in bed is estimated at 6 h 51 m asleep, inside the range the register states.
    @Test func eightHoursInBedIsAboutSixFiftyOneAsleep() {
        let asleep = on.asleepMainSleep(night((23, 0), to: (7, 0))).asleepDuration
        #expect(abs(asleep - 411.4 * 60) < 60)
        #expect(asleep > 6.75 * 3600)    // the register's range: 6 h 45 m
        #expect(asleep < 7.17 * 3600)    // to 7 h 10 m
    }

    /// The wake is what the phone sees most directly, so it does not move; the onset does.
    @Test func theEstimateMovesTheOnsetAndKeepsTheWake() {
        let episode = night((23, 0), to: (7, 0))
        let estimated = on.asleepMainSleep(episode)
        #expect(estimated.end == episode.end)
        #expect(estimated.start > episode.start)
        #expect(abs(estimated.start.timeIntervalSince(episode.start) - 68.6 * 60) < 60)
    }

    // MARK: What it does not touch

    /// A typed entry is the user's stated sleep (SCIENCE.md section 3, rule 5).
    @Test func atypedNightIsLeftAlone() {
        let typed = night((23, 0), to: (7, 0), quality: .manual)
        #expect(on.asleepMainSleep(typed) == typed)
    }

    /// `.recorded` time already is time asleep, from a wearable.
    @Test func recordedSleepIsLeftAlone() {
        let recorded = night((23, 0), to: (7, 0), quality: .recorded)
        #expect(on.asleepMainSleep(recorded) == recorded)
    }

    /// Boulos 2019 pools whole nights. Nothing there supports the same ratio for a nap.
    @Test func napsAreLeftAlone() {
        let nap = SleepEpisode(fragments: [DateInterval(start: clock.date(2031, 5, 1, 14, 0),
                                                        end: clock.date(2031, 5, 1, 14, 30))],
                               quality: .estimated, origins: [.motionDetected])
        let day = SleepDay(day: clock.day(2031, 5, 1), mainSleep: [], naps: [nap])
        #expect(on.asleepSeconds(of: day) == 30 * 60)
    }

    // MARK: Shape of the result

    /// A night already broken into fragments keeps its last fragment whole and loses time from
    /// the start, so the trimming never invents a gap.
    @Test func afragmentedNightLosesTimeFromTheStart() {
        let first = DateInterval(start: clock.date(2031, 5, 1, 23, 0), end: clock.date(2031, 5, 2, 2, 0))
        let second = DateInterval(start: clock.date(2031, 5, 2, 2, 20), end: clock.date(2031, 5, 2, 7, 0))
        let episode = SleepEpisode(fragments: [first, second], quality: .estimated, origins: [.motionDetected])
        let estimated = on.asleepMainSleep(episode)
        #expect(estimated.fragments.count == 2)
        #expect(estimated.fragments.last == second)
        #expect(estimated.fragments[0].end == first.end)
        #expect(estimated.fragments[0].start > first.start)
        #expect(abs(estimated.asleepDuration - episode.asleepDuration * 0.857) < 1)
    }

    /// The proportion holds whatever the night's length, and a longer night loses more.
    @Test func thelossGrowsWithTheNight() {
        for hours in [5.0, 6.5, 8.0, 9.5] {
            let start = clock.date(2031, 5, 1, 22, 0)
            let episode = SleepEpisode(fragments: [DateInterval(start: start,
                                                                end: start.addingTimeInterval(hours * 3600))],
                                       quality: .estimated, origins: [.motionDetected])
            let lost = episode.asleepDuration - on.asleepMainSleep(episode).asleepDuration
            #expect(abs(lost - hours * 3600 * 0.143) < 1)
        }
    }

    // MARK: What it does to the ledger

    /// The point of the estimate: a week of eight-hour nights is not a week without debt, because
    /// eight hours in bed is not eight hours asleep.
    @Test func sevenEightHourNightsLeaveADebtOnceItIsOn() {
        let firstDay = clock.day(2031, 5, 2)
        let days = (0..<7).map { offset -> SleepDay in
            let day = clock.adding(days: offset, to: firstDay)
            let wake = clock.calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
            let episode = SleepEpisode(fragments: [DateInterval(start: wake.addingTimeInterval(-8 * 3600),
                                                                end: wake)],
                                       quality: .estimated, origins: [.motionDetected])
            return SleepDay(day: day, mainSleep: [episode])
        }
        let today = days.last!.day
        let without = DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                         estimates: off)
        let with = DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                      estimates: on)
        #expect(without.balanceHours == 0)
        // Seven nights, each about 1 h 9 m short of an eight-hour sleep.
        #expect(abs(with.balanceHours - 7 * 8 * 0.143) < 0.2)
    }

    @Test func theEstimateCarriesItsLabelAndRange() {
        #expect(SleepEstimates.timeAsleep.section == "3.2")
        #expect(SleepEstimates.timeAsleep.provenance == .estimate)
        #expect(!SleepEstimates.timeAsleep.range.isEmpty)
        #expect(SleepEstimates.timeAsleep.restsOn.contains("Boulos"))
    }
}

/// The user's own fall-asleep allowance and the estimate must not charge for the same minutes
/// twice: `EpisodeMerger` has already taken the allowance off the start (SCIENCE.md 3.2).
@Suite struct SleepEstimatesAllowanceTests {
    let clock = TestClock(timeZone: "America/New_York")
    let on = SleepEstimates.live

    /// Eight hours in bed with a 15-minute allowance already applied reaches the same estimated
    /// time asleep as eight hours with no allowance: 6 h 51 m either way.
    @Test func anallowanceAlreadyAppliedIsCreditedBack() {
        let wake = clock.date(2031, 5, 2, 7, 0)
        let full = SleepEpisode(fragments: [DateInterval(start: wake.addingTimeInterval(-8 * 3600), end: wake)],
                                quality: .estimated, origins: [.motionDetected])
        let trimmed = SleepEpisode(fragments: [DateInterval(start: wake.addingTimeInterval(-8 * 3600 + 900),
                                                            end: wake)],
                                   quality: .estimated, origins: [.motionDetected])
        let withoutAllowance = on.asleepMainSleep(full).asleepDuration
        let withAllowance = on.asleepMainSleep(trimmed, alreadyTrimmed: 15 * 60).asleepDuration
        #expect(abs(withoutAllowance - withAllowance) < 1)
        // Charging twice would have cost another quarter of an hour.
        #expect(on.asleepMainSleep(trimmed).asleepDuration < withAllowance - 700)
    }

    /// A generous allowance leaves nothing to do rather than making the night shorter than the
    /// published ratio allows.
    @Test func agenerousAllowanceLeavesTheEpisodeAlone() {
        let wake = clock.date(2031, 5, 2, 7, 0)
        let episode = SleepEpisode(fragments: [DateInterval(start: wake.addingTimeInterval(-6 * 3600), end: wake)],
                                   quality: .estimated, origins: [.motionDetected])
        let estimated = on.asleepMainSleep(episode, alreadyTrimmed: 3 * 3600)
        #expect(estimated.asleepDuration == episode.asleepDuration)
    }
}

/// A night nobody knows: the model fills one and the ledger used to skip it, so the curve slept
/// while the debt stood still. SCIENCE.md 3.3.
@Suite struct UnknownNightFillTests {
    let clock = TestClock(timeZone: "America/New_York")

    /// Six-hour nights with an eight-hour target, then a day with nothing recorded.
    func history(gapOn gapIndex: Int, nights: Int = 10, hours: Double = 6) -> [SleepDay] {
        let firstDay = clock.day(2031, 5, 2)
        return (0..<nights).map { offset in
            let day = clock.adding(days: offset, to: firstDay)
            guard offset != gapIndex else { return SleepDay(day: day) }
            let wake = clock.calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
            let episode = SleepEpisode(fragments: [DateInterval(start: wake.addingTimeInterval(-hours * 3600),
                                                                end: wake)],
                                       quality: .estimated, origins: [.motionDetected])
            return SleepDay(day: day, mainSleep: [episode])
        }
    }

    @Test func theScheduleRecordsWhatTheyActuallySleep() {
        let days = history(gapOn: 9)
        let schedule = HabitualSchedule.from(days: days, through: days.last!.day, calendar: clock.calendar)
        #expect(abs((schedule.observedHours ?? 0) - 6) < 1e-9)
        #expect(schedule.daysUsed == 9)
    }

    /// The default keeps today's behaviour: the target fills the model's gap.
    @Test func thefillIsTheTargetUntilTheEstimateIsOn() {
        let days = history(gapOn: 9)
        let schedule = HabitualSchedule.from(days: days, through: days.last!.day, calendar: clock.calendar)
        let night = SleepHistory.habitualNight(on: days.last!.day, schedule: schedule, sleepNeedHours: 8,
                                               calendar: clock.calendar)
        #expect(abs((night?.duration ?? 0) - 8 * 3600) < 1)
        let estimated = SleepHistory.habitualNight(on: days.last!.day, schedule: schedule, sleepNeedHours: 8,
                                                   calendar: clock.calendar, estimates: .live)
        #expect(abs((estimated?.duration ?? 0) - 6 * 3600) < 1)
    }

    /// The point of the estimate: a missing night in a short-sleeping fortnight should not be
    /// counted as a night at target.
    @Test func thegapNoLongerInventsSleepTheyNeverHad() {
        let days = history(gapOn: 5)
        let today = days.last!.day
        let schedule = HabitualSchedule.from(days: days, through: today, calendar: clock.calendar)
        var estimates = SleepEstimates()
        estimates.fillUnknownWithObserved = true       // the efficiency estimate stays off here
        let skipping = DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar)
        let filling = DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                         estimates: estimates, observedHours: schedule.observedHours)
        // The window holds four days before the history begins and one gap inside it. Only the
        // gap is a missing observation, so only the gap is filled.
        let filled = filling.entries.filter(\.filledFromUsualNight)
        #expect(filled.count == 1)
        #expect(abs(filling.balanceHours - skipping.balanceHours - Double(filled.count) * 2) < 1e-9)
        for entry in filled {
            #expect(entry.containsEstimatedSleep)
            #expect(abs((entry.sleepHours ?? 0) - 6) < 1e-9)
        }
        // The gap inside the history is one of them.
        #expect(filled.contains { $0.day == clock.adding(days: 5, to: clock.day(2031, 5, 2)) })
    }

    /// Filling a night must not make the ledger look more certain than it is.
    @Test func afilledNightStillCountsAsADayWithoutData() {
        let days = history(gapOn: 5)
        let today = days.last!.day
        let schedule = HabitualSchedule.from(days: days, through: today, calendar: clock.calendar)
        var estimates = SleepEstimates()
        estimates.fillUnknownWithObserved = true
        let filling = DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                         estimates: estimates, observedHours: schedule.observedHours)
        #expect(filling.daysWithoutData > 0)
        #expect(filling.confidence == .low)
    }

    /// A day before the first recorded night is not a missing observation: the app was not
    /// watching. Filling it would extend the history backwards.
    @Test func daysBeforeTheHistoryBeginsAreLeftAlone() {
        let days = history(gapOn: 5)
        let today = days.last!.day
        let schedule = HabitualSchedule.from(days: days, through: today, calendar: clock.calendar)
        var estimates = SleepEstimates()
        estimates.fillUnknownWithObserved = true
        let ledger = DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                        estimates: estimates, observedHours: schedule.observedHours)
        let firstRecorded = days.first!.day
        for entry in ledger.entries where entry.day < firstRecorded {
            #expect(entry.sleepHours == nil)
            #expect(!entry.filledFromUsualNight)
        }
        // The model agrees: before the history it keeps the target, inside it the usual night.
        let input = SleepHistory.modelInput(days: days, schedule: schedule, sleepNeedHours: 8, acrophaseHours: 16.8,
                                           calendar: clock.calendar, estimates: estimates)
        let gapDay = clock.adding(days: 5, to: firstRecorded)
        let gapNight = input.sleep.first { clock.calendar.isDate($0.end, inSameDayAs: gapDay) }
        #expect(abs((gapNight?.duration ?? 0) - 6 * 3600) < 1)
    }

    /// A window that is mostly guesswork fills nothing: the sparse fixture once filled nine of
    /// fourteen days from five recorded nights.
    @Test func aMostlyEmptyWindowFillsNothing() {
        let firstDay = clock.day(2031, 5, 2)
        let days = (0..<14).map { offset -> SleepDay in
            let day = clock.adding(days: offset, to: firstDay)
            guard offset % 3 == 0 else { return SleepDay(day: day) }      // five recorded nights
            let wake = clock.calendar.date(bySettingHour: 7, minute: 0, second: 0, of: day)!
            return SleepDay(day: day, mainSleep: [SleepEpisode(
                fragments: [DateInterval(start: wake.addingTimeInterval(-6 * 3600), end: wake)],
                quality: .estimated, origins: [.motionDetected])])
        }
        let today = days.last!.day
        let schedule = HabitualSchedule.from(days: days, through: today, calendar: clock.calendar)
        var estimates = SleepEstimates()
        estimates.fillUnknownWithObserved = true
        let ledger = DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                        estimates: estimates, observedHours: schedule.observedHours)
        #expect(days.count(where: \.hasNightData) < DisplayConventions.debtFillMinimumNights)
        #expect(!ledger.entries.contains { $0.filledFromUsualNight })
    }

    /// Tonight isn't a missing night. Filling the days after the last recorded one added a night's
    /// debt at midnight, before there had been any night to miss.
    @Test func aNightNotRecordedYetAddsNoDebt() {
        let known = history(gapOn: -1)
        let last = known.last!.day
        let waiting = known + [SleepDay(day: clock.adding(days: 1, to: last)), SleepDay(day: clock.adding(days: 2, to: last))]
        let today = waiting.last!.day
        let schedule = HabitualSchedule.from(days: waiting, through: today, calendar: clock.calendar, estimates: .live)
        let ledger = DebtLedger.compute(days: waiting, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                        estimates: .live, observedHours: schedule.observedHours)
        #expect(!ledger.entries.contains { $0.filledFromUsualNight })
        #expect(ledger.entries.suffix(2).allSatisfy { $0.sleepHours == nil && $0.change == 0 })
        // Once a later night is known, the gap before it is a missing night and is filled.
        let later = Array(waiting.dropLast()) + [history(gapOn: -1, nights: 12).last!]
        let settled = DebtLedger.compute(days: later, today: today, sleepNeedHours: 8, calendar: clock.calendar,
                                         estimates: .live, observedHours: schedule.observedHours)
        #expect(settled.entries.filter { $0.filledFromUsualNight }.map { $0.day } == [clock.adding(days: 1, to: last)])
    }

    /// With every night alike, a filled one must cost exactly what a recorded one does, in the debt and
    /// in the model. The model used to be given the whole time in bed, and the debt charged the allowance twice.
    @Test(arguments: [0.0, 900.0]) func aFilledNightCountsLikeTheNightsAroundIt(allowance: TimeInterval) throws {
        let whole = history(gapOn: -1), gap = history(gapOn: 5)
        let today = whole.last!.day
        let schedule = HabitualSchedule.from(days: gap, through: today, calendar: clock.calendar,
                                             estimates: .live, fallAsleepAllowance: allowance)
        func balance(_ days: [SleepDay]) -> Double {
            DebtLedger.compute(days: days, today: today, sleepNeedHours: 8, calendar: clock.calendar, estimates: .live,
                               fallAsleepAllowance: allowance, observedHours: schedule.observedHours).balanceHours
        }
        #expect(abs(balance(whole) - balance(gap)) < 1e-6)
        func sleep(_ days: [SleepDay]) -> [DateInterval] {
            SleepHistory.modelInput(days: days, schedule: schedule, sleepNeedHours: 8, acrophaseHours: 16.8,
                                    calendar: clock.calendar, estimates: .live, fallAsleepAllowance: allowance).sleep
        }
        for (a, b) in zip(sleep(whole), sleep(gap)) { #expect(abs(a.duration - b.duration) < 1) }
        #expect(sleep(whole).count == sleep(gap).count)
    }

    /// Typed nights are the person's stated sleep, so the usual night made from them isn't cut either.
    @Test func aUsualNightMadeOfTypedNightsKeepsItsLength() {
        let days = history(gapOn: 5).map { day in
            SleepDay(day: day.day, mainSleep: day.mainSleep.map {
                SleepEpisode(fragments: $0.fragments, quality: .recorded, origins: [.typed])
            })
        }
        let schedule = HabitualSchedule.from(days: days, through: days.last!.day, calendar: clock.calendar, estimates: .live)
        #expect(abs((schedule.observedHours ?? 0) - 6) < 1e-9)
    }

    /// The night is a guess, but the nap was logged. It counts, as it does on every other day.
    @Test func aNapOnAFilledDayStillCounts() {
        var days = history(gapOn: 5)
        let schedule = HabitualSchedule.from(days: days, through: days.last!.day, calendar: clock.calendar, estimates: .live)
        func balance() -> Double {
            DebtLedger.compute(days: days, today: days.last!.day, sleepNeedHours: 8, calendar: clock.calendar,
                               estimates: .live, observedHours: schedule.observedHours).balanceHours
        }
        let before = balance()
        let noon = clock.calendar.date(bySettingHour: 12, minute: 0, second: 0, of: days[5].day)!
        days[5].naps = [SleepEpisode(fragments: [DateInterval(start: noon, duration: 1800)], quality: .recorded, origins: [.typed])]
        #expect(abs(before - balance() - 0.5) < 1e-9)
    }

    /// A check-in saves the prediction the person was looking at, estimates included.
    @Test(arguments: [IngreCircadianType?.none, .evening]) func aCheckInReadsTheCurveOnScreen(type: IngreCircadianType?) throws {
        let days = history(gapOn: 5)
        let forecast = EnergyForecaster(circadianType: type, sleepNeedHours: 8, calendar: clock.calendar,
                                        estimates: .live, fallAsleepAllowance: 900)
            .forecast(episodes: days.flatMap(\.episodes), for: days.last!.day)
        let sample = try #require(forecast.curve.dropFirst(60).first)
        let reading = try #require(forecast.checkInReading(at: sample.time, calendar: clock.calendar))
        #expect(abs(reading.predicted - sample.alertness) < 1e-9)
    }

    /// With no history at all there is no usual night, so the target is all there is.
    @Test func withoutAHistoryTheTargetRemains() {
        let estimates = SleepEstimates.live
        #expect(estimates.fillHours(target: 8, observed: nil) == 8)
        #expect(estimates.fillHours(target: 8, observed: 0) == 8)
        #expect(estimates.fillHours(target: 8, observed: 6.25) == 6.25)
    }
}
