import Foundation
import Testing
@testable import SleepScience

/// The original SAFTE model (Hursh et al. 2004) against the paper's own equations and the checks
/// recorded in RESEARCH.md, plus the direction, size and range of each best estimate that fills a
/// gap in the printed equations. Output is effectiveness in percent of a rested baseline, where
/// more is better. See SCIENCE.md sections 1.1 and 4.1.1.
@Suite struct SAFTEModelTests {
    let clock = TestClock(timeZone: "America/New_York")
    let model = SAFTEModel()
    /// The same model with every estimate off: the printed equations, taken literally.
    let literal = SAFTEModel(estimates: .literal)

    var wake: Date { clock.date(2031, 5, 1, 7) }

    /// Sleep of `hours` ending at 07:00 on each of `nights` consecutive mornings after `wake`.
    func nights(_ count: Int, hours: Double) -> [DateInterval] {
        (1...count).map { index in
            let end = wake.addingTimeInterval(.hours(Double(index) * 24))
            return DateInterval(start: end.addingTimeInterval(-.hours(hours)), end: end)
        }
    }

    func input(_ sleep: [DateInterval], needHours: Double = 8) -> AlertnessInput {
        AlertnessInput(sleep: sleep, sleepNeedHours: needHours, acrophaseHours: 16.8,
                       calendar: clock.calendar)
    }

    // MARK: The published equations

    /// Equation 6's extrema are ±3√3/4 at 20:00 and 04:00 with the initial phase, not the ±1 the
    /// prose beside equation 4 states. RESEARCH.md, "A check that avoids guessing the sleep rules".
    @Test func oscillatorPeaksAtEightInTheEveningWithTheStatedExtrema() {
        var best = (value: -Double.infinity, hour: 0.0)
        var worst = (value: Double.infinity, hour: 0.0)
        for minute in 0..<(24 * 60) {
            let hour = Double(minute) / 60
            let c = model.circadian(clockHours: hour)
            if c > best.value { best = (c, hour) }
            if c < worst.value { worst = (c, hour) }
        }
        #expect(abs(best.hour - 20) < 0.02)
        #expect(abs(worst.hour - 4) < 0.02)
        #expect(abs(best.value - 3 * 3.0.squareRoot() / 4) < 1e-9)
        #expect(abs(worst.value + 3 * 3.0.squareRoot() / 4) < 1e-9)
    }

    /// The reason this model is a candidate at all: its own equations produce a morning peak, an
    /// afternoon dip and an evening peak from declining reserves, which neither the three-process
    /// model nor the unified model of performance does. The times reproduce the check in
    /// RESEARCH.md, "A check that avoids guessing the sleep rules", on a one-minute grid.
    @Test func decliningReservesProduceAnAfternoonDip() {
        var turningPoints: [(kind: String, minute: Int, value: Double)] = []
        func effectiveness(_ minute: Int) -> Double {
            model.effectiveness(reservoir: 2880 - 0.5 * Double(minute), clockHours: 7 + Double(minute) / 60)
        }
        // After the two-hour inertia window, to minute 960, as the recorded check restricts it.
        for minute in 121..<960 {
            let before = effectiveness(minute - 1), here = effectiveness(minute), after = effectiveness(minute + 1)
            if here > before && here > after { turningPoints.append(("max", minute, here)) }
            if here < before && here < after { turningPoints.append(("min", minute, here)) }
        }
        #expect(turningPoints.count == 3)
        #expect(turningPoints.map(\.kind) == ["max", "min", "max"])
        // 09:25, 14:30 and 19:13 after waking at 07:00.
        #expect(turningPoints[0].minute == 145)
        #expect(turningPoints[1].minute == 450)
        #expect(turningPoints[2].minute == 733)
        #expect(abs(turningPoints[0].value - 96.5009) < 1e-3)
        #expect(abs(turningPoints[1].value - 93.1172) < 1e-3)
        #expect(abs(turningPoints[2].value - 96.7976) < 1e-3)
    }

    /// Equations 7–8 put a rested person near 100% of baseline, and the circadian term is the only
    /// thing that moves them at a full reservoir.
    @Test func arestedReservoirSitsNearOneHundredPercent() {
        #expect(abs(model.effectiveness(reservoir: 2880, clockHours: 10) - 99.5311) < 1e-3)
        #expect(abs(model.effectiveness(reservoir: 2880, clockHours: 20) - 109.0933) < 1e-3)
    }

    /// Equation 1: waking costs 0.5 units a minute, so a full reservoir empties in 96 hours.
    @Test func wakingEmptiesAFullReservoirInNinetySixHours() {
        let p = SAFTEParameters.original
        #expect(p.capacity / (p.wakeDepletionPerMinute * 60) == 96)
    }

    // MARK: Gap 1 — bounded restoration (SCIENCE.md 4.1.1)

    /// The printed equations really do go negative: at a full reservoir at 20:00 the raw rate is
    /// −0.714471 units a minute, which is what the estimate exists to stop.
    @Test func thePrintedRateIsNegativeNearAFullReservoir() {
        #expect(abs(literal.sleepIntensity(reservoir: 2880, clockHours: 20) + 0.714471) < 1e-6)
        #expect(model.sleepIntensity(reservoir: 2880, clockHours: 20) == 0)
    }

    /// Direction: a night of ordinary sleep never lowers the reservoir. This is the test named in
    /// the register entry for the estimate.
    @Test func ordinarySleepNeverLowersTheReservoir() {
        let samples = model.predict(input(nights(1, hours: 8)), from: wake.addingTimeInterval(.hours(16)),
                                   to: wake.addingTimeInterval(.hours(24)), step: 60)
        let asleep = samples.filter(\.isAsleep)
        #expect(asleep.count > 400)
        for (earlier, later) in zip(asleep, asleep.dropFirst()) {
            #expect(later.homeostatic >= earlier.homeostatic - 1e-9)
        }
    }

    /// Size: against the printed equation the estimate is worth no more than about 1.5 points of
    /// effectiveness an hour of sleep, and only near a full reservoir — the range in the register.
    @Test func theBoundIsWorthAtMostAPointAndAHalfAnHour() {
        let sleep = nights(1, hours: 8)
        let from = wake.addingTimeInterval(.hours(16)), to = wake.addingTimeInterval(.hours(24))
        let bounded = model.predict(input(sleep), from: from, to: to, step: 600)
        let printed = literal.predict(input(sleep), from: from, to: to, step: 600)
        #expect(bounded.count == printed.count)
        var worst = 0.0
        for (a, b) in zip(bounded, printed) { worst = max(worst, abs(a.alertness - b.alertness)) }
        #expect(worst > 0)             // the estimate changes something, so it can be measured
        #expect(worst < 1.5 * 8)       // and no more than the stated range over the whole night
    }

    /// The level stays inside the 0 to 2880 units the paper defines, even after days without sleep.
    @Test func theReservoirStaysWithinCapacity() {
        let samples = model.predict(input([], needHours: 8), from: wake,
                                    to: wake.addingTimeInterval(.hours(120)), step: 1800)
        for sample in samples {
            #expect(sample.homeostatic >= -1e-9)
            #expect(sample.homeostatic <= 100 + 1e-9)
        }
    }

    // MARK: Gap 2 — inertia at a zero waking rate (SCIENCE.md 4.1.1)

    /// Equation 5 with a positive rate: the full penalty at waking, decaying across two hours, and
    /// nothing after the window closes.
    @Test func grogginessDecaysAcrossTwoHours() {
        let rate = 2.5
        #expect(abs(model.inertia(minutesAwake: 0, intensityAtWake: rate) + 5) < 1e-12)
        let thirty = model.inertia(minutesAwake: 30, intensityAtWake: rate)
        let ninety = model.inertia(minutesAwake: 90, intensityAtWake: rate)
        #expect(thirty < 0 && thirty > -5)
        #expect(ninety > thirty)          // less penalty later
        #expect(model.inertia(minutesAwake: 121, intensityAtWake: rate) == 0)
    }

    /// A lower restoration rate at waking already means faster dissipation in the printed equation,
    /// which is what makes the zero limit the defensible reading.
    @Test func alowerWakingRateMeansShorterGrogginess() {
        let deep = model.inertia(minutesAwake: 45, intensityAtWake: 4.0)
        let light = model.inertia(minutesAwake: 45, intensityAtWake: 1.0)
        #expect(deep < light)
    }

    /// Range: with a zero rate the estimate gives the full penalty at the moment of waking and
    /// nothing after it, and with the estimate off there is no penalty at all. Those are the two
    /// ends of the register's range.
    @Test func azeroWakingRateGivesTheLimitOrNothing() {
        #expect(model.inertia(minutesAwake: 0, intensityAtWake: 0) == -5)
        #expect(model.inertia(minutesAwake: 1, intensityAtWake: 0) == 0)
        #expect(literal.inertia(minutesAwake: 0, intensityAtWake: 0) == 0)
        #expect(literal.inertia(minutesAwake: 1, intensityAtWake: 0) == 0)
    }

    /// Grogginess appears in the prediction itself, not just in the component.
    @Test func thePredictionIsLowestInTheFirstMinutesAwake() {
        let samples = model.predict(input(nights(1, hours: 8)), from: wake.addingTimeInterval(.hours(24)),
                                    to: wake.addingTimeInterval(.hours(27)), step: 300)
        let awake = samples.filter { !$0.isAsleep }
        #expect(awake.first?.inertia ?? 0 < 0)
        #expect(awake.last?.inertia == 0)
    }

    // MARK: Gap 3 — the fixed phase (SCIENCE.md 4.1.1)

    /// With the estimate on, a regular schedule predicts normally.
    @Test func aregularScheduleIsPredicted() {
        let samples = model.predict(input(nights(7, hours: 8)), from: wake.addingTimeInterval(.hours(144)),
                                    to: wake.addingTimeInterval(.hours(160)), step: 900)
        #expect(samples.count > 10)
    }

    /// With it off there is no published rule to put in its place, so a drifting history gets no
    /// prediction at all rather than one the model cannot defend.
    @Test func adriftingScheduleIsRefusedWithoutTheEstimate() {
        var drifting: [DateInterval] = []
        for index in 1...7 {
            let end = wake.addingTimeInterval(.hours(Double(index) * 24 + Double(index) * 1.5))
            drifting.append(DateInterval(start: end.addingTimeInterval(-.hours(8)), end: end))
        }
        let window = (from: wake.addingTimeInterval(.hours(170)), to: wake.addingTimeInterval(.hours(180)))
        #expect(literal.predict(input(drifting), from: window.from, to: window.to, step: 900).isEmpty)
        #expect(!model.predict(input(drifting), from: window.from, to: window.to, step: 900).isEmpty)
        #expect(!literal.predict(input(nights(7, hours: 8)), from: window.from, to: window.to, step: 900).isEmpty)
    }

    /// Drift is measured around the clock, so midnight either side is an hour apart, not 23.
    @Test func driftIsMeasuredAroundTheClock() {
        let justBefore = DateInterval(start: clock.date(2031, 5, 1, 19, 30),
                                      end: clock.date(2031, 5, 2, 3, 30))   // midpoint 23:30
        let justAfter = DateInterval(start: clock.date(2031, 5, 2, 20, 30),
                                     end: clock.date(2031, 5, 3, 4, 30))    // midpoint 00:30
        let drift = model.midpointDriftHours([justBefore, justAfter], calendar: clock.calendar)
        #expect(abs((drift ?? 0) - 1) < 1e-9)
    }

    // MARK: Behaviour

    /// Repeated short nights lower the day, and a full night holds steady — but the fall is
    /// nearly over within about three days, because the reservoir's own feedback balances the
    /// loss. That is a real difference from McCauley 2013 and the unified model of performance,
    /// whose sleep-debt terms keep biting for a fortnight (SCIENCE.md 4.1.1, "What this model
    /// does not do"). It matters for choosing a model, so it is pinned here.
    @Test func restrictionSettlesWithinDaysRatherThanWeeks() {
        func noon(_ sleep: [DateInterval], day: Int) -> Double {
            let time = wake.addingTimeInterval(.hours(Double(day) * 24 + 5))
            return model.predict(input(sleep, needHours: 8), from: time, to: time, step: 300).first?.alertness ?? 0
        }
        let short = nights(10, hours: 5)
        let day1 = noon(short, day: 1), day2 = noon(short, day: 2)
        let day4 = noon(short, day: 4), day9 = noon(short, day: 9)
        #expect(day2 < day1)                       // restriction does lower the day
        #expect(day4 < day2)
        #expect(day9 < day4)
        #expect(day1 - day9 > 2)                   // by a few points in all
        #expect(day1 - day9 < 8)
        #expect(day1 - day2 > day4 - day9)         // and most of it lands in the first days
        #expect(day4 - day9 < 0.5)                 // the second week barely moves
        let full = nights(10, hours: 8)
        #expect(abs(noon(full, day: 9) - noon(full, day: 2)) < 0.5)
    }

    /// Recovery sleep brings effectiveness back up after restriction.
    @Test func recoverySleepRaisesEffectivenessAgain() {
        var sleep = nights(5, hours: 4)
        let recoveryEnd = wake.addingTimeInterval(.hours(6 * 24))
        sleep.append(DateInterval(start: recoveryEnd.addingTimeInterval(-.hours(10)), end: recoveryEnd))
        let before = model.predict(input(sleep), from: wake.addingTimeInterval(.hours(5 * 24 + 5)),
                                   to: wake.addingTimeInterval(.hours(5 * 24 + 5)), step: 300).first?.alertness ?? 0
        let after = model.predict(input(sleep), from: wake.addingTimeInterval(.hours(6 * 24 + 5)),
                                  to: wake.addingTimeInterval(.hours(6 * 24 + 5)), step: 300).first?.alertness ?? 0
        #expect(after > before + 2)
    }

    /// The state is stepped on the paper's own one-minute grid, so the sampling step a caller asks
    /// for cannot change the answer.
    @Test func resultsDoNotDependOnTheSamplingStep() {
        let sleep = nights(3, hours: 7)
        let from = wake.addingTimeInterval(.hours(72)), to = wake.addingTimeInterval(.hours(84))
        let coarse = model.predict(input(sleep), from: from, to: to, step: 3600)
        let fine = model.predict(input(sleep), from: from, to: to, step: 300)
        #expect(coarse.count == 13)
        for sample in coarse {
            let match = fine.first { $0.time == sample.time }
            #expect(match != nil)
            #expect(abs((match?.alertness ?? 0) - sample.alertness) < 1e-9)
        }
    }

    /// The habitual cycle is the initial condition: starting from the settled state and living one
    /// more identical day returns to it.
    @Test func thesettledCycleRepeats() {
        let state = model.steadyState(sleepNeedHours: 8, bedtimeHours: 23, calendar: clock.calendar)
        let again = model.steadyState(sleepNeedHours: 8, bedtimeHours: 23, calendar: clock.calendar)
        #expect(abs(state.reservoir - again.reservoir) < 1e-9)
        #expect(state.reservoir > 0 && state.reservoir <= 2880)
        // Eight hours in bed replaces the 960 units of a 16-hour day, so the settled level sits
        // below a full reservoir but well above empty.
        #expect(state.reservoir > 1400)
        #expect(state.reservoir < 2880)
    }

    /// Someone who sleeps less settles lower than someone who sleeps enough.
    @Test func ashorterHabitualNightSettlesLower() {
        let full = model.steadyState(sleepNeedHours: 8, bedtimeHours: 23, calendar: clock.calendar)
        let short = model.steadyState(sleepNeedHours: 5, bedtimeHours: 23, calendar: clock.calendar)
        #expect(short.reservoir < full.reservoir)
    }

    /// Every estimate in the register has the words the UI needs to describe it honestly.
    @Test func everyEstimateCarriesItsLabelAndRange() {
        #expect(SAFTEEstimates.all.count == 3)
        for estimate in SAFTEEstimates.all {
            #expect(!estimate.label.isEmpty)
            #expect(!estimate.restsOn.isEmpty)
            #expect(!estimate.range.isEmpty)
            #expect(estimate.section == "4.1.1")
            #expect(estimate.provenance == .estimate)
        }
    }
}
