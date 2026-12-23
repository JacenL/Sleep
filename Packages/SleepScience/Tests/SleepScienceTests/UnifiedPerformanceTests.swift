import Foundation
import Testing
@testable import SleepScience

/// The unified model of performance (Ramakrishnan et al. 2016) against the papers' own equations and
/// statements. Output is PVT lapses, where more is worse. See SCIENCE.md section 4.3 and RESEARCH.md,
/// "Unified model of performance".
@Suite struct UnifiedPerformanceTests {
    let clock = TestClock(timeZone: "UTC")
    let model = UnifiedPerformanceModel()

    /// Scheduled waking at 07:00 on the last day of the assumed routine.
    var start: Date { clock.date(2031, 5, 1, 7) }
    var baseline: UnifiedPerformanceModel.Baseline { .init(lastWake: start, hoursInBed: 8) }

    /// Time in bed ending at 07:00 each morning, `hours[i]` on night i+1 after `start`.
    func nights(_ hours: [Double]) -> [DateInterval] {
        hours.enumerated().filter { $0.element > 0 }.map { index, length in
            let end = start.addingTimeInterval(.hours(Double(index + 1) * 24))
            return DateInterval(start: end.addingTimeInterval(-.hours(length)), end: end)
        }
    }

    func curve(_ sleep: [DateInterval], caffeine: [CaffeineIntake] = [], day: Int,
               from: Double = 0, to: Double = 16) -> [PerformanceSample] {
        let dayStart = start.addingTimeInterval(.hours(Double(day) * 24))
        return model.predict(sleep: sleep, caffeine: caffeine, baseline: baseline,
                             from: dayStart.addingTimeInterval(.hours(from)),
                             to: dayStart.addingTimeInterval(.hours(to)),
                             step: 300, calendar: clock.calendar)
    }

    /// Equation 3's waking branch has the closed form U − (U − S0)·exp(−t/τw), which the second paper
    /// prints as equation 4. One-minute integration must reproduce it.
    @Test func wakingBranchMatchesItsClosedForm() {
        let p = UnifiedPerformanceParameters.lapses
        var state = UnifiedPerformanceModel.State(homeostatic: 0.5, sleepDebt: 0)
        for hour in 1...24 {
            state = model.advance(state, seconds: .hours(1), asleep: false)
            let closed = p.upperAsymptote - (p.upperAsymptote - 0.5) * exp(-Double(hour) / p.wakeTimeConstantHours)
            #expect(abs(state.homeostatic - closed) < 1e-9)
        }
    }

    /// Sleep debt follows dDebt/dt = (Loss − Debt)/τLA with Loss = 1 awake and −2 asleep (equations 5a,
    /// 5b), and never falls below −0.11 (equation 5 of the caffeine paper).
    @Test func sleepDebtRisesAwakeFallsAsleepAndHasAFloor() {
        let tauLA = 7.0 * 24
        var state = UnifiedPerformanceModel.State(homeostatic: 0, sleepDebt: 0)
        state = model.advance(state, seconds: .hours(16), asleep: false)
        #expect(abs(state.sleepDebt - (1 - exp(-16 / tauLA))) < 1e-9)

        var deep = UnifiedPerformanceModel.State(homeostatic: 0, sleepDebt: 0.5)
        for _ in 0..<60 { deep = model.advance(deep, seconds: .hours(8), asleep: true) }
        #expect(deep.sleepDebt == UnifiedPerformanceParameters.lapses.debtFloor)
    }

    /// A settled 8 h routine repeats: the state at one waking is the state at the next.
    @Test func steadyStateRepeats() {
        let settled = model.steadyState(timeInBedHours: 8)
        var next = model.advance(settled, seconds: .hours(16), asleep: false)
        next = model.advance(next, seconds: .hours(8), asleep: true)
        #expect(abs(next.homeostatic - settled.homeostatic) < 1e-9)
        #expect(abs(next.sleepDebt - settled.sleepDebt) < 1e-9)
        // Study T1's baseline was 8 h in bed, and the paper computed S0 = 0.50 lapses from it (Table 3).
        #expect(abs(settled.homeostatic - 0.5) < 0.6)
    }

    /// A rested day stays in the range the papers' baseline days show, and the circadian process alone is
    /// worst in the small hours and best in the late afternoon: C peaks at about 01:45 and bottoms at 17:45.
    @Test func restedDayStaysLowAndPeaksInTheEvening() {
        let samples = curve(nights(Array(repeating: 8, count: 3)), day: 1)
        let awake = samples.filter { !$0.isAsleep }
        #expect(awake.allSatisfy { $0.value >= 0 && $0.value < 8 })

        let worstHour = (0...95).map { Double($0) / 4 }.max { model.circadian(clockHours: $0) < model.circadian(clockHours: $1) }!
        let bestHour = (0...95).map { Double($0) / 4 }.min { model.circadian(clockHours: $0) < model.circadian(clockHours: $1) }!
        #expect(abs(worstHour - 1.75) < 0.3)
        #expect(abs(bestHour - 17.75) < 0.3)
        // The five harmonics make one smooth swing a day: no second afternoon hump on this scale either.
        let values = (0...287).map { model.circadian(clockHours: Double($0) / 12) }
        var turningPoints = 0
        for index in 1..<(values.count - 1) {
            let previous: Double = values[index - 1]
            let current: Double = values[index]
            let next: Double = values[index + 1]
            if (current > previous && current > next) || (current < previous && current < next) {
                turningPoints += 1
            }
        }
        #expect(turningPoints == 2)
    }

    /// What this model exists for: under repeated short nights performance keeps worsening, because the
    /// lower asymptote follows a sleep debt with a seven-day time constant. v1's homeostatic process
    /// settles within a few days (SCIENCE.md section 4, "Known limitation").
    @Test func repeatedShortNightsKeepGettingWorse() {
        let restricted = nights(Array(repeating: 5, count: 14))
        func middayLapses(day: Int) -> Double {
            curve(restricted, day: day, from: 5, to: 5)[0].value
        }
        let days = (1...14).map(middayLapses)
        #expect(zip(days, days.dropFirst()).allSatisfy { $0 < $1 })
        // Still climbing in the second week, not flat.
        #expect(days[13] - days[6] > 0.5)
        #expect(days[13] > days[0] + 3)

        let rested = (1...14).map { day in curve(nights(Array(repeating: 8, count: 14)), day: day, from: 5, to: 5)[0].value }
        #expect(zip(rested, rested.dropFirst()).allSatisfy { abs($0 - $1) < 0.2 })
        #expect(days[13] > rested[13] + 4)
    }

    /// Recovery nights bring performance back, and the debt floor caps how much banking sleep can help
    /// (equation 5 of the caffeine paper).
    @Test func recoveryImprovesPerformanceAndBankingIsCapped() {
        let restrictedThenRecovered = nights(Array(repeating: 5, count: 7) + Array(repeating: 9, count: 3))
        let worst = curve(restrictedThenRecovered, day: 7, from: 5, to: 5)[0].value
        let after = curve(restrictedThenRecovered, day: 10, from: 5, to: 5)[0].value
        #expect(after < worst)

        let banked = model.steadyState(timeInBedHours: 12)
        #expect(banked.sleepDebt == UnifiedPerformanceParameters.lapses.debtFloor)
    }

    /// The caffeine factor gPD: below 1 (an improvement), largest about an hour after a swallowed dose,
    /// fading over hours, stronger and longer for a larger dose. Equations 6a, 6b with Table 3's values.
    @Test func caffeineFactorShapeFollowsTheEquations() {
        let taken = start
        func factor(_ milligrams: Double, after hours: Double, _ form: CaffeineIntake.Formulation = .swallowed) -> Double {
            model.caffeineFactor(at: taken.addingTimeInterval(.hours(hours)),
                                 doses: [CaffeineIntake(time: taken, milligrams: milligrams, formulation: form)])
        }
        #expect(factor(200, after: -1) == 1)
        #expect(factor(0, after: 1) == 1)

        let times = (1...480).map { Double($0) / 60 }
        let peak = times.min { factor(200, after: $0) < factor(200, after: $1) }!
        #expect(abs(peak - 1.03) < 0.1)                    // ln(ka/kc)/(ka − kc) with ka = 2.06, kc = 0.354
        #expect(abs(factor(200, after: peak) - 0.422) < 0.01)
        #expect(factor(600, after: peak) < factor(200, after: peak))
        #expect(factor(200, after: 8) > factor(200, after: 2))
        #expect(factor(200, after: 8) < 1)
        // Gum is absorbed faster, so its peak comes sooner.
        let gumPeak = times.min { factor(200, after: $0, .gum) < factor(200, after: $1, .gum) }!
        #expect(gumPeak < peak)

        // Repeated doses compound, as the 2014 paper's extension does.
        let two = [CaffeineIntake(time: taken, milligrams: 200),
                   CaffeineIntake(time: taken.addingTimeInterval(.hours(4)), milligrams: 200)]
        let single = [CaffeineIntake(time: taken, milligrams: 200)]
        let later = taken.addingTimeInterval(.hours(5))
        #expect(model.caffeineFactor(at: later, doses: two) < model.caffeineFactor(at: later, doses: single))
    }

    /// Caffeine multiplies predicted performance (equation 1), so it cuts lapses most when there are most
    /// to cut: the paper reports a larger benefit after 23 h awake than after 11 h (study V4).
    @Test func caffeineHelpsMoreWhenPerformanceIsWorse() {
        let deprived: [DateInterval] = []   // awake from the baseline waking onward
        func benefit(afterHoursAwake hours: Double) -> Double {
            let dose = CaffeineIntake(time: start.addingTimeInterval(.hours(hours)), milligrams: 200)
            let at = dose.time.addingTimeInterval(.hours(1))
            let withCaffeine = model.predict(sleep: deprived, caffeine: [dose], baseline: baseline,
                                             from: at, to: at, step: 300, calendar: clock.calendar)[0]
            return withCaffeine.caffeineFree - withCaffeine.value
        }
        #expect(benefit(afterHoursAwake: 23) > benefit(afterHoursAwake: 11))
        #expect(benefit(afterHoursAwake: 11) > 0)
    }

    /// Total sleep deprivation: lapses climb across the night and are worst in the early morning, as the
    /// circadian and homeostatic processes add up.
    @Test func sleepDeprivationWorsensAcrossTheNight() {
        let samples = model.predict(sleep: [], baseline: baseline, from: start,
                                    to: start.addingTimeInterval(.hours(30)), step: 900,
                                    calendar: clock.calendar)
        let worst = samples.max { $0.value < $1.value }!
        let hour = clock.calendar.decimalHours(of: worst.time)
        #expect(hour > 3 && hour < 9)
        #expect(worst.value > samples[0].value + 5)
    }

    /// A finer integration step must not change the answer: the one-minute grid is an implementation
    /// detail, not a parameter.
    @Test func resultsDoNotDependOnTheIntegrationStep() {
        let fine = UnifiedPerformanceModel(integrationStep: 10)
        let sleep = nights([8, 5, 5, 5, 8])
        let at = start.addingTimeInterval(.hours(4 * 24 + 6))
        let coarse = model.predict(sleep: sleep, baseline: baseline, from: at, to: at, step: 300,
                                   calendar: clock.calendar)[0]
        let exact = fine.predict(sleep: sleep, baseline: baseline, from: at, to: at, step: 300,
                                 calendar: clock.calendar)[0]
        #expect(abs(coarse.value - exact.value) < 0.01)
    }

    /// Mean response time uses the same equations with its own parameters (Table 3), in milliseconds.
    ///
    /// Its output is **not** an absolute response time: on a settled 8 h routine this gives 68 ms at
    /// waking, because both papers add a per-study constant δ to the model's output before comparing it
    /// with data. Only differences within one simulation mean anything. The same holds for lapses, where
    /// a rested morning comes out at 1.7 rather than zero.
    @Test func meanResponseTimeIsAComparisonNotAnAbsoluteTime() {
        let rt = UnifiedPerformanceModel(parameters: .meanResponseTime, caffeine: .meanResponseTime)
        let settled = rt.steadyState(timeInBedHours: 8)
        let atWake = rt.performance(settled, at: start, calendar: clock.calendar).value
        #expect(abs(atWake - 68) < 2)

        // A fortnight of 5 h nights slows the predicted mean response time by tens of milliseconds.
        func midday(_ hours: [Double], model: UnifiedPerformanceModel) -> Double {
            let at = start.addingTimeInterval(.hours(14 * 24 + 5))
            return model.predict(sleep: nights(hours), baseline: baseline, from: at, to: at, step: 300,
                                 calendar: clock.calendar)[0].value
        }
        let short = midday(Array(repeating: 5, count: 14), model: rt)
        let full = midday(Array(repeating: 8, count: 14), model: rt)
        #expect(short - full > 20 && short - full < 200)
    }
}
