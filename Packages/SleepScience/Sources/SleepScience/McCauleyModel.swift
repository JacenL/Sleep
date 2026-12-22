import Foundation

/// One point of a predicted lapse curve. More lapses is worse.
public struct LapseSample: Sendable, Hashable {
    public var time: Date
    /// Expected lapses (reactions over 500 ms) on a 10-minute PVT, as a group average. Only a prediction of
    /// performance while awake: during sleep it is the state the next waking starts from.
    public var lapses: Double
    public var isAsleep: Bool
}

/// The performance model of McCauley et al. (2013), for research only (SCIENCE.md section 4.2).
///
/// It is not an `AlertnessModel` on purpose. Its output is a count of slow reactions with no published conversion
/// to alertness, so nothing that reads the app's energy scale can be handed it by mistake.
public struct McCauleyModel: Sendable {
    /// The nightly routine assumed before the recorded history (supplement section 3).
    public struct Baseline: Sendable, Equatable {
        /// The last waking of the routine. Everything after it comes from the recorded sleep.
        public var lastWake: Date
        public var hoursInBed: Double

        public init(lastWake: Date, hoursInBed: Double) {
            self.lastWake = lastWake
            self.hoursInBed = hoursInBed
        }
    }

    struct State: Equatable {
        /// p, lapses.
        var lapses: Double
        /// u, the slow effect of sleep history on p.
        var modulation: Double
        /// κ, the size of the circadian swing.
        var amplitude: Double
    }

    public var parameters: McCauleyParameters

    public init(parameters: McCauleyParameters = .published) {
        self.parameters = parameters
    }

    /// Samples at `start`, `start + step`, … up to and including `end`, none before `baseline.lastWake`. `sleep` is
    /// time in bed, which is what the model was fitted to. The paper excludes travel and other shifts of the body
    /// clock (p.1995).
    public func predict(sleep: [DateInterval], baseline: Baseline, calendar: Calendar,
                        from start: Date, to end: Date, step: TimeInterval) -> [LapseSample] {
        precondition(step > 0, "step must be positive")
        precondition(start >= baseline.lastWake, "nothing is predicted for the assumed routine")
        let sleep = IntervalMath.union(sleep).filter { $0.start >= baseline.lastWake }
        var time = baseline.lastWake
        var state = steadyState(hoursInBed: baseline.hoursInBed, wake: calendar.decimalHours(of: baseline.lastWake))
        var next = 0

        var samples: [LapseSample] = []
        var sampleTime = start
        while sampleTime <= end {
            while next < sleep.count, sleep[next].start <= sampleTime {
                if time < sleep[next].start {
                    state = advance(state, from: time, to: sleep[next].start, awake: true, calendar: calendar)
                    time = sleep[next].start
                }
                guard sleep[next].end <= sampleTime else { break }
                state = advance(state, from: time, to: sleep[next].end, awake: false, calendar: calendar)
                time = sleep[next].end
                next += 1
            }
            let asleep = next < sleep.count && sleep[next].start <= sampleTime
            if sampleTime > time {
                state = advance(state, from: time, to: sampleTime, awake: !asleep, calendar: calendar)
                time = sampleTime
            }
            samples.append(LapseSample(time: sampleTime, lapses: state.lapses, isAsleep: asleep))
            sampleTime = sampleTime.addingTimeInterval(step)
        }
        return samples
    }

    private func advance(_ state: State, from start: Date, to end: Date, awake: Bool, calendar: Calendar) -> State {
        advance(state, hours: end.timeIntervalSince(start) / 3600, awake: awake) { elapsed in
            calendar.decimalHours(of: start.addingTimeInterval(elapsed * 3600))
        }
    }

    // MARK: Equations (Table 1)

    /// Eqs. 2–7 over one stretch of sleep or wake. u and κ have exact solutions. Eq. 2 is linear in p, so its own
    /// decay is exact too and only the driving term is integrated, by Simpson's rule.
    func advance(_ state: State, hours: Double, awake: Bool, clockHours: (Double) -> Double) -> State {
        guard hours > 0 else { return state }
        let rate = awake ? parameters.wakeRate : parameters.sleepRate
        let decay = parameters.modulationDecay

        func drivers(_ t: Double) -> (modulation: Double, amplitude: Double) {
            if awake {
                let ceiling = parameters.amplitudeCeiling
                return (state.modulation * exp(parameters.modulationGrowth * t),
                        ceiling / (1 + (ceiling / state.amplitude - 1) * exp(-parameters.amplitudeRate * t)))
            }
            return (state.modulation * exp(decay * t) + expm1(decay * t) / decay,
                    state.amplitude * exp(-parameters.amplitudeRate * t))
        }
        func forcing(_ t: Double) -> Double {
            let (modulation, amplitude) = drivers(t)
            let circadian = sin(2 * .pi * (clockHours(t) - parameters.phaseHours) / 24)
            return rate * parameters.modulationScale * modulation
                + amplitude * (circadian + (awake ? parameters.wakeOffset : parameters.sleepOffset))
                + (awake ? 0 : rate * parameters.modulationScale / decay)
        }

        let pieces = max(1, Int((hours * 12).rounded(.up)))
        let width = hours / Double(pieces)
        let half = exp(rate * width / 2), full = exp(rate * width)
        var lapses = state.lapses, left = forcing(0)
        for piece in 0..<pieces {
            let middle = forcing((Double(piece) + 0.5) * width), right = forcing(Double(piece + 1) * width)
            lapses = full * lapses + width / 6 * (full * left + 4 * half * middle + right)
            left = right
        }
        let (modulation, amplitude) = drivers(hours)
        return State(lapses: lapses, modulation: modulation, amplitude: amplitude)
    }

    /// The state at waking that repeats every day with `bed` hours in bed until `wake` on the clock (S10–S13).
    func steadyState(hoursInBed bed: Double, wake: Double) -> State {
        let up = 24 - bed
        // Below the first bound lapses grow every day. From 12 hours the circadian swing dies out.
        precondition(bed > 24 * (1 - parameters.criticalWakeShare) && bed < 12, "no steady state exists")
        let decay = parameters.modulationDecay, rate = parameters.amplitudeRate
        func day(_ state: State) -> State {
            let evening = advance(state, hours: up, awake: true) { wake + $0 }
            return advance(evening, hours: bed, awake: false) { wake + up + $0 }
        }
        // Each state's daily change is linear once the ones before it repeat, so each has one fixed point.
        let modulation = expm1(decay * bed) / decay / -expm1(parameters.modulationGrowth * up + decay * bed)
        let amplitude = parameters.amplitudeCeiling * expm1(rate * (up - bed)) / expm1(rate * up)
        let fromZero = day(State(lapses: 0, modulation: modulation, amplitude: amplitude)).lapses
        let lapses = fromZero / -expm1(parameters.wakeRate * up + parameters.sleepRate * bed)
        return State(lapses: lapses, modulation: modulation, amplitude: amplitude)
    }
}
