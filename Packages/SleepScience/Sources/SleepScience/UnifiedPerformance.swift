import Foundation

/// The unified model of performance (UMP), published in full by Ramakrishnan et al.
///
/// Sources, both read on 2026-12-22:
/// - Ramakrishnan S, Wesensten NJ, Balkin TJ, Reifman J. *A unified model of performance for predicting
///   the effects of sleep and caffeine.* Sleep. 2016;39(1):249–262 — Table 2 (equations 1–5b) and the
///   parameter fit for study T1.
/// - Ramakrishnan S, Wesensten NJ, Kamimori GH, Moon JE, Balkin TJ, Reifman J. *A unified model of
///   performance for predicting the effects of sleep and caffeine.* Sleep. 2016;39(10):1827–1841 —
///   Table 2 (equations 1–6b, adding the caffeine factor and the lower bound on sleep debt) and Table 3
///   (every parameter with its standard error).
///
/// The output is **predicted group-average performance on a 10-minute psychomotor vigilance task**:
/// either lapses (responses slower than 500 ms) or mean response time in milliseconds. Higher is worse.
/// It is not this app's alertness scale and there is no published conversion between them
/// (SCIENCE.md section 4.3).
///
/// Why it is here: v1's homeostatic process settles within a few days of repeated short sleep, while
/// laboratory data show performance still worsening after two weeks (SCIENCE.md section 4, "Known
/// limitation"). The UMP carries a sleep-debt state with a seven-day time constant that reproduces
/// that, and it is the only model we have found whose published parameters also cover caffeine.
public struct UnifiedPerformanceParameters: Sendable, Hashable {
    /// Upper asymptote of the homeostatic process S, in the output's units. Table 3.
    public var upperAsymptote: Double
    /// Time constant of rising sleep pressure while awake, in hours. Table 3, τw.
    public var wakeTimeConstantHours: Double
    /// Time constant of falling sleep pressure while asleep, in hours. Table 3, τs.
    public var sleepTimeConstantHours: Double
    /// Initial value of S at the start of a simulation, in the output's units. Table 3, S0.
    public var initialHomeostatic: Double
    /// Amplitude of the circadian process C, in the output's units. Table 3, κ.
    public var circadianAmplitude: Double
    /// Circadian phase in hours of local clock time. Table 3, φ.
    public var circadianPhaseHours: Double
    /// Time constant of the rise and fall of sleep debt, in **days**. Table 3, τLA.
    public var sleepDebtTimeConstantDays: Double
    /// Initial value of the lower asymptote L, in the output's units. Table 3, L0.
    public var initialLowerAsymptote: Double
    /// Amplitudes of the five circadian harmonics. Equation 2: a1…a5.
    public var harmonics: [Double]
    /// Period of the circadian oscillator in hours. Equation 2, τ ("~24 h").
    public var periodHours: Double
    /// Lower bound on sleep debt, as a multiple of the upper asymptote. 2016;39(10) equation 5: `−0.11U`.
    /// It caps the benefit of banking sleep.
    public var debtFloor: Double

    /// PVT lapses, the configuration used for every published prediction in 2016;39(10).
    /// Table 3, "Lapse" column: U 18.4 (0.7) lapses, τw 40.0 (3.2) h, τs 2.1 (0.1) h, S0 0.5 (0.7) lapses,
    /// κ 3.3 (0.3) lapses, φ 2.3 (0.3) h, τLA 7.0 (1.7) d, L0 0.0 (0.0) lapses.
    public static let lapses = Self(upperAsymptote: 18.4, wakeTimeConstantHours: 40.0,
                                    sleepTimeConstantHours: 2.1, initialHomeostatic: 0.5,
                                    circadianAmplitude: 3.3, circadianPhaseHours: 2.3,
                                    sleepDebtTimeConstantDays: 7.0, initialLowerAsymptote: 0.0,
                                    harmonics: [0.97, 0.22, 0.07, 0.03, 0.001], periodHours: 24,
                                    debtFloor: -0.11)

    /// Mean response time in milliseconds. Table 3, "Mean RT" column: U 497 (31) ms, τw 23.0 (3.2) h,
    /// τs 4.0 (1.0) h, S0 176 (15) ms, κ 75 (7) ms, φ 2.5 (0.2) h, τLA 7.0 (2.6) d, L0 140 (14) ms.
    public static let meanResponseTime = Self(upperAsymptote: 497, wakeTimeConstantHours: 23.0,
                                              sleepTimeConstantHours: 4.0, initialHomeostatic: 176,
                                              circadianAmplitude: 75, circadianPhaseHours: 2.5,
                                              sleepDebtTimeConstantDays: 7.0, initialLowerAsymptote: 140,
                                              harmonics: [0.97, 0.22, 0.07, 0.03, 0.001], periodHours: 24,
                                              debtFloor: -0.11)

    /// The fit to study T1 printed in 2016;39(1), p. 254: U 18.35 (0.73) lapses, τw 40.00 (3.19) h,
    /// τs 2.11 (0.11) h, S0 0.00 (0.66) lapses, κ 3.26 (0.26) lapses, φ 2.31 (0.26) h, τLA 7.00 (1.67) d,
    /// L0 −4.96 (0.00) lapses. Kept for checking only: its L0 is below the floor that the later paper
    /// added, and the app uses the rounded values above, as the caffeine paper does.
    public static let lapsesStudyT1 = Self(upperAsymptote: 18.35, wakeTimeConstantHours: 40.00,
                                           sleepTimeConstantHours: 2.11, initialHomeostatic: 0.00,
                                           circadianAmplitude: 3.26, circadianPhaseHours: 2.31,
                                           sleepDebtTimeConstantDays: 7.00, initialLowerAsymptote: -4.96,
                                           harmonics: [0.97, 0.22, 0.07, 0.03, 0.001], periodHours: 24,
                                           debtFloor: -0.11)
}

/// One dose of caffeine. The model's dose is in grams (2016;39(10), Table 3 gives M0 and z in g⁻¹).
public struct CaffeineIntake: Sendable, Hashable {
    /// How caffeine was taken. It only changes the absorption rate (Table 3, citing reference 21).
    public enum Formulation: Sendable, Hashable {
        /// Swallowed: coffee, tea, a capsule or a soft drink. ka = 2.06 (0.36) h⁻¹.
        case swallowed
        /// Chewing gum, absorbed through the mouth. ka = 3.21 (0.78) h⁻¹.
        case gum

        public var absorptionRatePerHour: Double {
            switch self {
            case .swallowed: 2.06
            case .gum: 3.21
            }
        }
    }

    public var time: Date
    public var milligrams: Double
    public var formulation: Formulation

    public init(time: Date, milligrams: Double, formulation: Formulation = .swallowed) {
        self.time = time
        self.milligrams = milligrams
        self.formulation = formulation
    }

    var grams: Double { milligrams / 1000 }
}

/// Parameters of the caffeine factor gPD. 2016;39(10), Table 3, "Caffeine effect gPD model" rows,
/// which the paper takes from Ramakrishnan et al., J Theor Biol 2014 (its reference 5).
public struct CaffeineFactorParameters: Sendable, Hashable {
    /// Amplitude slope M0, per gram: how large the effect of a dose is. 9.86 (1.80) g⁻¹ for lapses.
    public var amplitudeSlopePerGram: Double
    /// Basal elimination rate k0, per hour: how long the effect lasts. 0.49 (0.17) h⁻¹.
    public var basalEliminationRatePerHour: Double
    /// Decay constant z, per gram: how the dose lengthens the effect. 1.63 (1.61) g⁻¹.
    public var decayConstantPerGram: Double

    /// For PVT lapses. Table 3, "Lapse" column.
    public static let lapses = Self(amplitudeSlopePerGram: 9.86, basalEliminationRatePerHour: 0.49,
                                    decayConstantPerGram: 1.63)
    /// For mean response time. Table 3, "Mean RT" column: M0 3.59 (0.66) g⁻¹, k0 and z as for lapses.
    public static let meanResponseTime = Self(amplitudeSlopePerGram: 3.59,
                                              basalEliminationRatePerHour: 0.49,
                                              decayConstantPerGram: 1.63)
}

/// One point of a predicted performance curve, in the parameters' own units.
public struct PerformanceSample: Sendable, Hashable {
    public var time: Date
    /// Predicted performance with caffeine: Pc = P0 · gPD (2016;39(10), equation 1).
    public var value: Double
    /// The same instant with no caffeine, P0 (equation 2). Equal to `value` when nothing was taken.
    public var caffeineFree: Double
    /// Homeostatic process S (equation 3).
    public var homeostatic: Double
    /// Circadian process C, unscaled by κ (equation 2).
    public var circadian: Double
    /// Sleep debt, which sets the lower asymptote L = U · Debt (equations 4, 5a, 5b).
    public var sleepDebt: Double
    /// The caffeine factor gPD at this instant: 1 with no caffeine, below 1 while it is working.
    public var caffeineFactor: Double
    public var isAsleep: Bool
}

/// Integrates the UMP over a sleep history. Pure value types in, samples out.
///
/// The equations are integrated on a one-minute grid rather than in closed form, because the lower
/// asymptote moves with sleep debt and the published floor on that debt (`−0.11U`) is applied to the
/// solution. `UnifiedPerformanceTests` checks the waking branch against its closed-form solution,
/// `U − (U − S0)·exp(−t/τw)`, which the 2016;39(10) paper prints as equation 4.
public struct UnifiedPerformanceModel: Sendable {
    public var parameters: UnifiedPerformanceParameters
    public var caffeine: CaffeineFactorParameters
    /// Integration step in seconds. One minute, as the paper's own figures are drawn per minute.
    public var integrationStep: TimeInterval

    public init(parameters: UnifiedPerformanceParameters = .lapses,
                caffeine: CaffeineFactorParameters = .lapses,
                integrationStep: TimeInterval = 60) {
        self.parameters = parameters
        self.caffeine = caffeine
        self.integrationStep = integrationStep
    }

    /// State of the model at one instant.
    public struct State: Sendable, Hashable {
        public var homeostatic: Double
        public var sleepDebt: Double

        public init(homeostatic: Double, sleepDebt: Double) {
            self.homeostatic = homeostatic
            self.sleepDebt = sleepDebt
        }
    }

    /// The circadian process C at local clock time `clockHours`. Equation 2.
    public func circadian(clockHours: Double) -> Double {
        var sum = 0.0
        for (index, amplitude) in parameters.harmonics.enumerated() {
            let harmonic = Double(index + 1)
            sum += amplitude * sin(harmonic * 2 * .pi * (clockHours + parameters.circadianPhaseHours)
                                   / parameters.periodHours)
        }
        return sum
    }

    /// The caffeine factor gPD at `time` for every dose taken at or before it.
    ///
    /// Equation 6a reads `gPD(t,c) = [1 + Mc·(ka/(ka − kc))·{exp[−kc(t − t0)] − exp[−ka(t − t0)]}]⁻¹`
    /// for t ≥ t0, with `Mc = M0·c` and `kc = k0·exp(−z·c)` (equation 6b). The inverse applies to the
    /// whole bracket: the paper multiplies performance by this factor (equation 1) and caffeine
    /// *improves* performance, so the factor has to be below 1. Doses compound by multiplying their
    /// factors, which is how the 2014 paper extends it to repeated doses.
    public func caffeineFactor(at time: Date, doses: [CaffeineIntake]) -> Double {
        var factor = 1.0
        for dose in doses where dose.time <= time && dose.milligrams > 0 {
            let hours = time.timeIntervalSince(dose.time) / 3600
            let c = dose.grams
            let ka = dose.formulation.absorptionRatePerHour
            let kc = caffeine.basalEliminationRatePerHour * exp(-caffeine.decayConstantPerGram * c)
            guard abs(ka - kc) > 1e-9 else { continue }
            let amplitude = caffeine.amplitudeSlopePerGram * c
            let shape = (ka / (ka - kc)) * (exp(-kc * hours) - exp(-ka * hours))
            factor *= 1 / (1 + amplitude * shape)
        }
        return factor
    }

    /// Advances S and the sleep debt by `seconds`, either asleep or awake.
    ///
    /// Sleep debt: `dDebt/dt = (Loss − Debt)/τLA` with `Loss = 1` awake and `−2` asleep (equations 5a,
    /// 5b), solved exactly over the step because Loss is constant within it, then held at or above the
    /// floor. S: `dS/dt = (U − S)/τw` awake, `(L − S)/τs` asleep with `L = U·Debt` (equations 3, 4),
    /// integrated with the midpoint of the moving L.
    public func advance(_ state: State, seconds: TimeInterval, asleep: Bool) -> State {
        let hours = seconds / 3600
        let tauLA = parameters.sleepDebtTimeConstantDays * 24
        let loss = asleep ? -2.0 : 1.0
        let nextDebt = max(loss + (state.sleepDebt - loss) * exp(-hours / tauLA), parameters.debtFloor)

        var homeostatic = state.homeostatic
        if asleep {
            // L moves while S chases it, so use the average of the two endpoints over the step.
            let lower = parameters.upperAsymptote * (state.sleepDebt + nextDebt) / 2
            homeostatic = lower + (homeostatic - lower) * exp(-hours / parameters.sleepTimeConstantHours)
        } else {
            let upper = parameters.upperAsymptote
            homeostatic = upper + (homeostatic - upper) * exp(-hours / parameters.wakeTimeConstantHours)
        }
        return State(homeostatic: homeostatic, sleepDebt: nextDebt)
    }

    /// Performance at one instant from a state. Equation 1.
    public func performance(_ state: State, at time: Date, calendar: Calendar,
                            doses: [CaffeineIntake] = [], asleep: Bool = false) -> PerformanceSample {
        let clockHours = calendar.decimalHours(of: time)
        let c = circadian(clockHours: clockHours)
        let p0 = state.homeostatic + parameters.circadianAmplitude * c
        let factor = caffeineFactor(at: time, doses: doses)
        return PerformanceSample(time: time, value: p0 * factor, caffeineFree: p0,
                                 homeostatic: state.homeostatic, circadian: c,
                                 sleepDebt: state.sleepDebt, caffeineFactor: factor, isAsleep: asleep)
    }

    /// The nightly routine assumed before the recorded history, as in `McCauleyModel.Baseline`.
    public struct Baseline: Sendable, Equatable {
        /// The last waking of the routine. Everything after it comes from the recorded sleep.
        public var lastWake: Date
        /// Hours in bed each night of that routine.
        public var hoursInBed: Double

        public init(lastWake: Date, hoursInBed: Double) {
            self.lastWake = lastWake
            self.hoursInBed = hoursInBed
        }
    }

    /// Samples from `start` to `end` inclusive, every `step`, given time in bed and any caffeine.
    ///
    /// `sleep` is time in bed, which is what the model was fitted to (the papers' schedules are stated in
    /// TIB). The simulation starts at `baseline.lastWake` from the settled state of that routine, which is
    /// how the papers' baseline phases begin.
    public func predict(sleep: [DateInterval], caffeine doses: [CaffeineIntake] = [], baseline: Baseline,
                        from start: Date, to end: Date, step: TimeInterval,
                        calendar: Calendar) -> [PerformanceSample] {
        precondition(step > 0, "step must be positive")
        precondition(start >= baseline.lastWake, "nothing is predicted for the assumed routine")
        let episodes = IntervalMath.union(sleep).filter { $0.end > baseline.lastWake }
            .sorted { $0.start < $1.start }
        var state = steadyState(timeInBedHours: baseline.hoursInBed)
        var time = baseline.lastWake
        var samples: [PerformanceSample] = []
        var sampleTime = start

        func asleep(at instant: Date) -> Bool {
            episodes.contains { $0.start <= instant && instant < $0.end }
        }

        while sampleTime <= end {
            // Advance to the sample, stopping at every state change so no step straddles one.
            while time < sampleTime {
                let isAsleep = asleep(at: time)
                var next = min(time.addingTimeInterval(integrationStep), sampleTime)
                for episode in episodes {
                    if episode.start > time, episode.start < next { next = episode.start }
                    if episode.end > time, episode.end < next { next = episode.end }
                }
                state = advance(state, seconds: next.timeIntervalSince(time), asleep: isAsleep)
                time = next
            }
            samples.append(performance(state, at: sampleTime, calendar: calendar, doses: doses,
                                       asleep: asleep(at: sampleTime)))
            sampleTime = sampleTime.addingTimeInterval(step)
        }
        return samples
    }

    /// The state **at waking** for someone who has kept the same routine for a long time:
    /// `timeInBedHours` in bed every night, the rest of the cycle awake.
    ///
    /// The papers' baseline phases work this way: 2016;39(1) says S0 and L0 "were computed" from the
    /// habitual schedule rather than fitted freely. One cycle is a contraction on (S, Debt), so iterating
    /// it converges on the unique repeating solution. The published starting values are the seed only.
    public func steadyState(timeInBedHours: Double, cycleHours: Double = 24) -> State {
        precondition(timeInBedHours > 0 && timeInBedHours < cycleHours)
        var state = State(homeostatic: parameters.initialHomeostatic,
                          sleepDebt: parameters.initialLowerAsymptote / parameters.upperAsymptote)
        let awake = (cycleHours - timeInBedHours) * 3600
        let asleep = timeInBedHours * 3600
        for _ in 0..<2000 {
            let before = state
            state = advance(state, seconds: awake, asleep: false)
            state = advance(state, seconds: asleep, asleep: true)
            if abs(state.homeostatic - before.homeostatic) < 1e-12,
               abs(state.sleepDebt - before.sleepDebt) < 1e-12 { break }
        }
        return state
    }
}
