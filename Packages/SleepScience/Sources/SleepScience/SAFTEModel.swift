import Foundation

/// Published parameters of the original fixed-capacity SAFTE model, as specified in
/// docs/SCIENCE.md section 4.1.1. Every value was checked against the authors' proof of
/// Hursh et al., *Fatigue Models for Applied Research in Warfighting*, Aviat Space Environ
/// Med 2004;75(3 Suppl):A44–53, on 2026-12-18 and 2026-12-22.
///
/// The revision on p. 7 (Eq. 10) is deliberately absent: it changes capacity during sleep,
/// raises feedback to 0.00312 and lowers the cap to 3.4. Mixing it with these constants
/// would be neither published version.
public struct SAFTEParameters: Sendable, Equatable {
    /// Reservoir capacity in units. p. 3, Eq. 1.
    public var capacity: Double = 2880
    /// Units consumed per waking minute. p. 3, Eq. 1: 0.5t empties a full reservoir in 96 h.
    public var wakeDepletionPerMinute: Double = 0.5
    /// Feedback of reservoir deficit on sleep intensity, per unit per minute. pp. 3–4, Eq. 3.
    public var deficitFeedback: Double = 0.0026564
    /// Weight of the circadian term in sleep intensity. pp. 3–4, Eq. 4.
    public var intensityOscillatorWeight: Double = 0.55
    /// Upper cap on sleep intensity, units per minute. pp. 3–4, Eq. 4.
    public var intensityCap: Double = 4.4
    /// Minutes at the start of every sleep bout that restore nothing. Paragraph before Eq. 5,
    /// which starts the delay at the end of wakefulness: each new bout begins with it.
    public var fragmentationDelayMinutes: Double = 5

    /// Size of the sleep-inertia penalty at the moment of waking, in effectiveness points. p. 4, Eq. 5.
    public var inertiaMagnitude: Double = 5
    /// Decay constant of inertia, per minute divided by intensity. p. 4, Eq. 5.
    public var inertiaDecay: Double = 0.04
    /// Minutes after waking over which Eq. 5 applies; zero after that. p. 4, Eq. 5.
    public var inertiaWindowMinutes: Double = 120

    /// Circadian phase in local clock hours. pp. 4–5, Eq. 6 gives 18:00 as the initial value.
    public var phaseHours: Double = 18
    /// Weight of the 12 h harmonic. pp. 4–5, Eq. 6.
    public var secondHarmonicWeight: Double = 0.5
    /// Offset of the 12 h harmonic, in hours. pp. 4–5, Eq. 6.
    public var secondHarmonicOffsetHours: Double = 3

    /// Circadian amplitude at full reservoir, in effectiveness points. p. 5, Eqs. 7–8.
    public var circadianAmplitudeAtCapacity: Double = 7
    /// Extra circadian amplitude at an empty reservoir. p. 5, Eqs. 7–8.
    public var circadianAmplitudeFromDeficit: Double = 5

    public init() {}

    /// The original 2004 fixed-capacity parameters.
    public static let original = SAFTEParameters()
}

/// The original SAFTE model: a reservoir of sleep capacity, depleted while awake and
/// refilled in sleep at an intensity that depends on the deficit and the body clock
/// (docs/SCIENCE.md section 4.1.1).
///
/// Its output is predicted cognitive effectiveness as a percentage of a rested baseline,
/// its own published unit. That is not this app's 1–21 alertness scale and no published
/// conversion exists, so nothing here is drawn on the energy curve. `ThreeProcessModel`
/// still produces every number the app shows.
///
/// Three things the printed equations leave open are filled in by labelled best estimates
/// (`SAFTEEstimates`, SCIENCE.md section 1.1). Turning them off restores the literal
/// printed behaviour, which is how their effect is measured.
///
/// The paper's own discretisation is one minute, so the state is stepped on a one-minute
/// grid whatever `step` the caller asks for, and sampled within a minute at the constant
/// rate that minute uses. Results therefore do not depend on the sampling step.
public struct SAFTEModel: AlertnessModel {
    public var parameters: SAFTEParameters
    public var estimates: SAFTEEstimates

    public init(parameters: SAFTEParameters = .original, estimates: SAFTEEstimates = .default) {
        self.parameters = parameters
        self.estimates = estimates
    }

    /// Reservoir, bout and waking state between minutes.
    public struct State: Sendable, Equatable {
        public var reservoir: Double
        /// Minutes since the current bout began; nil while awake.
        public var minutesIntoBout: Double?
        /// Minutes since the last waking; nil before the first one in the window.
        public var minutesSinceWake: Double?
        /// Restoration rate in the final minute of the last bout, which drives Eq. 5.
        public var intensityAtWake: Double
    }

    // MARK: Prediction

    public func predict(_ input: AlertnessInput, from start: Date, to end: Date,
                        step: TimeInterval) -> [AlertnessSample] {
        precondition(step > 0, "step must be positive")
        let sleep = IntervalMath.union(input.sleep)
        let lowConfidence = IntervalMath.union(input.lowConfidence)

        // Gap 3 (SCIENCE.md 4.1.1): with the fixed-phase estimate switched off there is no
        // published rule to put in its place, so the model declines to predict a history
        // whose sleep has drifted rather than pretend the phase followed it.
        if !estimates.holdPhaseFixed,
           let drift = midpointDriftHours(sleep, calendar: input.calendar),
           drift > estimates.phaseDriftToleranceHours {
            return []
        }

        // Initial condition (SCIENCE.md section 4): start from the state of someone who has
        // kept the habitual routine long enough for it to repeat, then run the real history.
        // The routine is the habitual need, centred on the usual midpoint of this history, so
        // one unusual night cannot set the starting state.
        let midpoint = habitualMidpointHours(sleep, calendar: input.calendar) ?? 3
        let bedtime = (midpoint - input.sleepNeedHours / 2 + 24).truncatingRemainder(dividingBy: 24)
        var state = steadyState(sleepNeedHours: input.sleepNeedHours, bedtimeHours: bedtime,
                                calendar: input.calendar)
        var simulationStart = sleep.first.map { min($0.start, start) } ?? start
        if let wake = input.initialWake, wake <= simulationStart {
            simulationStart = wake
            state.minutesIntoBout = nil
            state.minutesSinceWake = 0
        }

        var samples: [AlertnessSample] = []
        var nextSample = start
        run(from: simulationStart, to: end, sleep: sleep, calendar: input.calendar, state: &state) { minuteStart, rate, state, asleep in
            while nextSample < minuteStart.addingTimeInterval(60), nextSample <= end {
                guard nextSample >= minuteStart else { nextSample = nextSample.addingTimeInterval(step); continue }
                let minutes = nextSample.timeIntervalSince(minuteStart) / 60
                let reservoir = bounded(state.reservoir + rate * minutes)
                let deficit = parameters.capacity - reservoir
                let c = circadian(clockHours: input.calendar.decimalHours(of: nextSample))
                let reserve = 100 * reservoir / parameters.capacity
                let oscillator = (parameters.circadianAmplitudeAtCapacity
                    + parameters.circadianAmplitudeFromDeficit * deficit / parameters.capacity) * c
                var penalty = 0.0
                if !asleep, let since = state.minutesSinceWake {
                    penalty = inertia(minutesAwake: since + minutes, intensityAtWake: state.intensityAtWake)
                }
                let confidence: Confidence =
                    lowConfidence.contains { $0.contains(nextSample) } ? .low : .normal
                samples.append(AlertnessSample(time: nextSample,
                                               alertness: reserve + oscillator + penalty,
                                               homeostatic: reserve, circadian: oscillator, ultradian: 0,
                                               inertia: penalty, isAsleep: asleep, confidence: confidence))
                nextSample = nextSample.addingTimeInterval(step)
            }
        }
        return samples
    }

    // MARK: Components

    /// The two-harmonic oscillator at local clock time. pp. 4–5, Eq. 6.
    /// Its extrema are ±3√3/4, which the prose beside Eq. 4 understates as ±1.
    public func circadian(clockHours: Double) -> Double {
        let p = parameters.phaseHours
        return cos(2 * .pi * (clockHours - p) / 24)
            + parameters.secondHarmonicWeight
            * cos(4 * .pi * (clockHours - p - parameters.secondHarmonicOffsetHours) / 24)
    }

    /// Restoration in units per minute at a reservoir level and clock time. pp. 3–4, Eqs. 3–4.
    /// With the bounding estimate on, never negative (SCIENCE.md 4.1.1, gap 1).
    public func sleepIntensity(reservoir: Double, clockHours: Double) -> Double {
        let deficit = parameters.capacity - reservoir
        let raw = parameters.deficitFeedback * deficit
            - parameters.intensityOscillatorWeight * circadian(clockHours: clockHours)
        let capped = min(raw, parameters.intensityCap)
        return estimates.boundRestoration ? max(0, capped) : capped
    }

    /// The inertia penalty, in effectiveness points, `minutesAwake` after waking. p. 4, Eq. 5.
    ///
    /// Gap 2 (SCIENCE.md 4.1.1): Eq. 5 divides by the restoration rate at waking. When that
    /// rate is zero the estimate takes the limit from above — the full penalty at the moment
    /// of waking and nothing after it. With the estimate off there is no penalty at all,
    /// which is the only other way to avoid dividing by zero.
    public func inertia(minutesAwake: Double, intensityAtWake: Double) -> Double {
        guard minutesAwake >= 0, minutesAwake <= parameters.inertiaWindowMinutes else { return 0 }
        guard intensityAtWake > 0 else {
            guard estimates.instantInertiaAtZeroIntensity else { return 0 }
            return minutesAwake == 0 ? -parameters.inertiaMagnitude : 0
        }
        return -parameters.inertiaMagnitude
            * exp(-parameters.inertiaDecay * minutesAwake / intensityAtWake)
    }

    /// Effectiveness in percent for a reservoir level and clock time, ignoring inertia.
    /// p. 5, Eqs. 7–8.
    public func effectiveness(reservoir: Double, clockHours: Double) -> Double {
        let deficit = parameters.capacity - reservoir
        return 100 * reservoir / parameters.capacity
            + (parameters.circadianAmplitudeAtCapacity
               + parameters.circadianAmplitudeFromDeficit * deficit / parameters.capacity)
            * circadian(clockHours: clockHours)
    }

    // MARK: Simulation

    /// Steps the reservoir minute by minute, calling `emit` at the start of each minute with
    /// the rate that minute uses, so a caller can sample anywhere inside it.
    private func run(from start: Date, to end: Date, sleep: [DateInterval], calendar: Calendar,
                     state: inout State,
                     emit: (Date, Double, State, Bool) -> Void) {
        var time = start
        var index = 0
        while time <= end {
            while index < sleep.count, sleep[index].end <= time { index += 1 }
            let asleep = index < sleep.count && sleep[index].contains(time)

            var rate: Double
            if asleep {
                let into = (state.minutesIntoBout ?? -1) >= 0 ? state.minutesIntoBout! : 0
                state.minutesIntoBout = into
                state.minutesSinceWake = nil
                rate = into < parameters.fragmentationDelayMinutes
                    ? 0
                    : sleepIntensity(reservoir: state.reservoir,
                                     clockHours: calendar.decimalHours(of: time))
                state.intensityAtWake = rate
            } else {
                if state.minutesIntoBout != nil {
                    state.minutesIntoBout = nil
                    state.minutesSinceWake = 0
                }
                rate = -parameters.wakeDepletionPerMinute
            }

            emit(time, rate, state, asleep)

            state.reservoir = bounded(state.reservoir + rate)
            if asleep { state.minutesIntoBout = (state.minutesIntoBout ?? 0) + 1 }
            if let since = state.minutesSinceWake { state.minutesSinceWake = since + 1 }
            time = time.addingTimeInterval(60)
        }
    }

    /// Gap 1 (SCIENCE.md 4.1.1): the level stays within the 0 to 2880 units the paper defines.
    private func bounded(_ reservoir: Double) -> Double {
        guard estimates.boundRestoration else { return reservoir }
        return min(max(reservoir, 0), parameters.capacity)
    }

    /// The reservoir at waking and at bedtime for someone who has slept `sleepNeedHours`
    /// from `bedtimeHours` every day for long enough that the cycle repeats.
    public func steadyState(sleepNeedHours: Double, bedtimeHours: Double,
                            calendar: Calendar) -> State {
        let minutesAsleep = Int((sleepNeedHours * 60).rounded())
        var state = State(reservoir: parameters.capacity, minutesIntoBout: nil,
                          minutesSinceWake: 0, intensityAtWake: 0)
        var previous = Double.infinity
        for _ in 0..<400 {
            var clock = bedtimeHours
            // One cycle: the sleep bout, then the waking day.
            for minute in 0..<minutesAsleep {
                let rate = Double(minute) < parameters.fragmentationDelayMinutes
                    ? 0
                    : sleepIntensity(reservoir: state.reservoir, clockHours: clock)
                state.intensityAtWake = rate
                state.reservoir = bounded(state.reservoir + rate)
                clock = (clock + 1.0 / 60).truncatingRemainder(dividingBy: 24)
            }
            let waking = 1440 - minutesAsleep
            state.reservoir = bounded(state.reservoir
                                      - parameters.wakeDepletionPerMinute * Double(waking))
            if abs(state.reservoir - previous) < 1e-9 { break }
            previous = state.reservoir
        }
        // Hand back the state at the start of the habitual bout.
        state.minutesIntoBout = nil
        state.minutesSinceWake = nil
        return state
    }

    /// How far the sleep midpoint moves across the history, in hours, or nil when there is
    /// not enough sleep to tell. Used only to decide whether a fixed phase is defensible.
    public func midpointDriftHours(_ sleep: [DateInterval], calendar: Calendar) -> Double? {
        guard let offsets = midpointOffsets(sleep, calendar: calendar), offsets.count >= 2,
              let low = offsets.min(), let high = offsets.max() else { return nil }
        return high - low
    }

    /// The usual midpoint of the history, in local clock hours: the median, so one unusual
    /// night does not move it. Nil when the history has no sleep at all.
    public func habitualMidpointHours(_ sleep: [DateInterval], calendar: Calendar) -> Double? {
        guard let offsets = midpointOffsets(sleep, calendar: calendar), !offsets.isEmpty,
              let first = sleep.first else { return nil }
        let reference = calendar.decimalHours(of: first.start.addingTimeInterval(first.duration / 2))
        let sorted = offsets.sorted()
        let median = sorted.count % 2 == 1
            ? sorted[sorted.count / 2]
            : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        return (reference + median + 24).truncatingRemainder(dividingBy: 24)
    }

    /// Each night's midpoint as hours from the first night's, measured around the clock so
    /// that 23:30 and 00:30 are an hour apart, not 23.
    private func midpointOffsets(_ sleep: [DateInterval], calendar: Calendar) -> [Double]? {
        guard let first = sleep.first else { return nil }
        let reference = calendar.decimalHours(of: first.start.addingTimeInterval(first.duration / 2))
        return sleep.map { interval in
            let point = calendar.decimalHours(of: interval.start.addingTimeInterval(interval.duration / 2))
            let raw = (point - reference).truncatingRemainder(dividingBy: 24)
            if raw > 12 { return raw - 24 }
            if raw < -12 { return raw + 24 }
            return raw
        }
    }
}
