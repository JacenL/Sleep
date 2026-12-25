import Foundation

/// Published parameters of the three-process model of alertness, as implemented
/// in v1 (docs/SCIENCE.md section 4). Every value here was checked against the
/// cited source on 2026-11-13. Nothing in this file is a display convention;
/// those live in `DisplayConventions`.
///
/// Sources, abbreviated below:
/// - "2004": Åkerstedt, Folkard & Portin, Aviat Space Environ Med 2004;75(3 Suppl):A75–83.
/// - "2008": Åkerstedt et al., Chronobiol Int 2008;25(2):309–319.
/// - "Ingre": Ingre et al., PLoS One 2014;9(10):e108679, equations 1.1–1.8.
/// - "1995": Åkerstedt & Folkard, in Vigilance et transports, PUL 1995:199–206.
public struct ThreeProcessParameters: Sendable, Equatable {
    /// Upper asymptote of S. 2004 p.A76 ("U upper asymptote (14.3)"); Ingre ("ha = 14.3").
    public var upperAsymptote: Double = 14.3
    /// Lower asymptote of S. 2004 p.A76 ("L lower asymptote (2.4)"); Ingre ("la = 2.4").
    public var lowerAsymptote: Double = 2.4
    /// Rate of decay of S while awake, per hour. 2004 p.A76 ("e^(−0.0353t)"); Ingre eq 1.1 ("d = −0.0353").
    public var wakeDecayRate: Double = -0.0353

    /// S at sleep onset in the definition of the recovery rate g. Ingre: g = log((ha − 14.0)/(ha − 7.96))/8;
    /// 2004 p.A76 gives 7.96 as the default "value of S at retiring".
    public var recoveryDefinitionStart: Double = 7.96
    /// S reached after a full habitual night in the definition of g. Ingre (see `recoveryDefinitionStart`);
    /// 2004 p.A76 gives 14 as the default "value of S at awakening".
    public var recoveryDefinitionEnd: Double = 14.0

    /// Breakpoint below which recovery during sleep is linear (the "brake"). 2008 abstract
    /// ("12.2 on the 1-21 unit scale"); Ingre eqs 1.3–1.5 ("bl = 12.2"). 2004 used 12.5.
    public var brakePoint: Double = 12.2
    /// Whether the brake applies. On in v1 (decision D1, 2026-11-13). Off only reproduces the
    /// original exponential recovery (Ingre eq 1.2) for golden test 7.
    public var brakeEnabled: Bool = true

    /// Circadian mesor. Ingre eq 1.7 ("Cm = 0").
    public var circadianMesor: Double = 0
    /// Circadian amplitude. Ingre eq 1.7 ("Ca = 2.5"); 2004 p.A76 ("M amplitude (2.5)").
    public var circadianAmplitude: Double = 2.5
    /// Default circadian acrophase, in hours of local clock time. Ingre ("default circadian phase (p = 16.8)").
    /// The 2004 paper gives no default value.
    public var defaultAcrophaseHours: Double = 16.8

    /// 12 h component mesor. Ingre eq 1.8 ("Um = −.5").
    public var ultradianMesor: Double = -0.5
    /// 12 h component amplitude. Ingre eq 1.8 ("Ua = .5"); 2004 p.A77 ("amplitude of 0.5 units").
    public var ultradianAmplitude: Double = 0.5
    /// Offset of the 12 h component from the circadian acrophase, in hours: U = Um + Ua·cos(2π(h − p − 3)/12).
    /// Ingre eq 1.8. The 2004 form, mesor − Mu·cos(2π/12·(t − (p − 3))), is the same curve.
    public var ultradianPhaseOffsetHours: Double = 3

    /// Whether sleep inertia W is added to A. Off in v1 (decision D2, 2026-11-13): 2004 p.A76 says W is
    /// "presently excluded", and Ingre found adding W worsened fit ("default parameters of process W were exaggerated").
    public var includeSleepInertia: Bool = false
    /// Initial magnitude of sleep inertia. Ingre eq 1.6 ("Wc = −5.72"); 2004 p.A76 gives 5.7, subtracted.
    public var inertiaMagnitude: Double = -5.72
    /// Recovery rate of sleep inertia, per hour. Ingre eq 1.6 ("Wd = −1.51"). Use the rate and equation from
    /// the same paper. The conversion from the 2004 rate is unconfirmed.
    public var inertiaDecayRate: Double = -1.51

    /// Level on the 1–21 scale at which predicted sleepiness becomes a risk: "'7' to a sleepiness threshold
    /// (EOG slow eye movements)", 2004 p.A77; also 1995.
    public var sleepinessThreshold: Double = 7

    /// Bottom of the model's output scale: "The scale of the model ranges normally from 1–21", 2004 p.A77.
    public var scaleMinimum: Double = 1

    public init() {}

    /// The values verified for v1.
    public static let published = ThreeProcessParameters()

    /// Ingre Table 2, model 6d: S with the brake plus C, at the phase for the rated circadian type. U is left
    /// out, offset and all, because the paper fitted better without it once the phase was adjusted
    /// (6d log L −10074.5, 6c with U −10083.5).
    public static let typeAdjusted: ThreeProcessParameters = {
        var parameters = published
        parameters.ultradianMesor = 0
        parameters.ultradianAmplitude = 0
        return parameters
    }()

    /// Recovery rate g for a habitual sleep need of `sleepNeedHours`, per hour. The model handles sleep need
    /// "by adjusting the time constant of the S function to reach full recovery in the time indicated as
    /// habitual sleep duration. The default value is 8 h" (2004 p.A78; decision D3). g(8) ≈ −0.3813.
    public func sleepRecoveryRate(sleepNeedHours: Double) -> Double {
        log((upperAsymptote - recoveryDefinitionEnd) / (upperAsymptote - recoveryDefinitionStart)) / sleepNeedHours
    }
}

/// McCauley et al., Sleep 2013;36(12):1987–1997, doi:10.5665/sleep.3246. Group-average lapses on a 10-minute
/// psychomotor vigilance test (PVT), from scheduled time in bed. Table 2 on p.1990, equations in Table 1 on p.1988.
/// Checked against the paper on 2026-12-22. The printed values are rounded: see RESEARCH.md, "McCauley 2013".
public struct McCauleyParameters: Sendable, Equatable {
    /// αw, build-up rate of p while awake, per hour. Table 2.
    public var wakeRate = -0.028
    /// αs, dissipation rate of p during sleep, per hour. Table 2.
    public var sleepRate = -0.26
    /// β, scaling of u in p. One value for sleep and wake. Table 2.
    public var modulationScale = -0.26
    /// ηw, build-up rate of u while awake, per hour. Table 2.
    public var modulationGrowth = 0.0074
    /// Ac, the share of the day awake beyond which impairment escalates from day to day. p.1988 ("Ac = 0.84").
    public var criticalWakeShare = 0.84
    /// μw, offset of the circadian process while awake. Table 2.
    public var wakeOffset = 0.33
    /// μs, offset of the circadian process during sleep. Table 2.
    public var sleepOffset = -1.5
    /// φ, phase of the circadian process in local clock hours. Table 2.
    public var phaseHours = 21.2
    /// λw = −λs, rate of change of the circadian amplitude, per hour. Table 2.
    public var amplitudeRate = 0.49
    /// ξ, ceiling of the circadian amplitude. Table 2.
    public var amplitudeCeiling = 1.09

    /// ηs, decay rate of u during sleep, per hour. Eq. 4.
    public var modulationDecay: Double { criticalWakeShare / (criticalWakeShare - 1) * modulationGrowth }

    /// Time in bed of the control group in study A1, which the predictions are compared with here. p.1989.
    public static let controlHoursInBed = 8.0
    /// The part of the waking day the paper averages for a daily value, in hours after waking. Figs. 6 and 7.
    public static let dailyAverageWindow = 2.0...14.0
    /// Root mean square error in lapses against the group averages of studies B1–B3, which were not used for
    /// fitting. p.1992 ("RMSE though, which is 2.29").
    public static let validationError = 2.29

    public init() {}
    public static let published = McCauleyParameters()
}

/// Ingre et al. (2014), doi:10.1371/journal.pone.0108679, Results, text preceding
/// Figure 6. These are four group estimates from one self-rated question, never a classification
/// inferred from bedtime or phone motion. The question also offered "extreme morning type", but the
/// paper reports no phase for it, so neither do we.
public enum IngreCircadianType: String, CaseIterable, Sendable {
    case morning, intermediate, evening, extremeEvening

    /// Predicted phase of C in decimal local hours for models 6c and 6d (Table 2).
    public var phaseHours: Double {
        switch self {
        case .morning: 14.61
        case .intermediate: 15.28
        case .evening: 15.95
        case .extremeEvening: 16.62
        }
    }
}

/// Miley, Kecklund & Åkerstedt (2016), Methods, doi:10.1007/s41105-016-0048-8.
/// The app uses adapted English labels, not an independently validated questionnaire.
public enum SleepinessScale {
    /// Ordered responses in version B, from most alert to sleepiest.
    public static let range = 1...9
    /// Participants rate the preceding five minutes.
    public static let recallInterval: TimeInterval = 5 * 60
}

/// Clocks & Sleep 2021, 3(2), article 19, §3.3. Exponential time constant
/// for subjective sleepiness on waking (20.2 min, SE 11.5 min).
enum WakeParameters {
    static let timeConstant: TimeInterval = 20.2 * 60
}
