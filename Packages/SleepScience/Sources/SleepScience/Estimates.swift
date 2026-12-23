import Foundation

/// Best estimates: values the published papers do not settle, filled in from what their
/// results do support (docs/SCIENCE.md section 1.1, step 3).
///
/// Nothing here is a published parameter. Those live in `Parameters.swift`, each cited to a
/// paper. Nothing here is a drawing or bookkeeping choice either; those live in
/// `DisplayConventions.swift`. An estimate changes a prediction, so each one below:
///
/// - has its derivation and likely range written in `docs/SCIENCE.md` before the code,
/// - appears in the register of best estimates in section 1.1 of that file,
/// - carries a switch that restores the literal printed behaviour of the source, so the
///   difference the estimate makes can always be measured,
/// - and is named wherever its result appears, with its range, per section 10.
///
/// The `label` and `range` strings are the text the UI uses. They are not decoration: a
/// number from an estimate may not be shown without them.

/// How far a value sits from the published science, so the UI can say which it is.
public enum Provenance: String, Sendable, Codable, CaseIterable {
    /// An equation and parameters taken from a paper, in its own units.
    case published
    /// Our best estimate from study results, where no paper settles the case.
    case estimate
    /// A way of presenting something, not a claim about the world.
    case convention
}

/// One best estimate, with the words the UI needs to describe it honestly.
public struct Estimate: Sendable, Equatable {
    /// Short name, as the register in SCIENCE.md section 1.1 lists it.
    public let label: String
    /// What it rests on, in one plain sentence.
    public let restsOn: String
    /// The likely range, in plain words. Never narrower than the sources support.
    public let range: String
    /// The section of docs/SCIENCE.md that derives it.
    public let section: String

    public init(label: String, restsOn: String, range: String, section: String) {
        self.label = label
        self.restsOn = restsOn
        self.range = range
        self.section = section
    }

    public var provenance: Provenance { .estimate }
}

/// Estimates that fill the three gaps in the original SAFTE equations
/// (docs/SCIENCE.md section 4.1.1). Each flag defaults to the estimate; setting it to
/// `false` runs the printed equations literally, which is how the difference is measured.
public struct SAFTEEstimates: Sendable, Equatable {
    /// Floor the restoration rate at zero and keep the reservoir within 0 to 2880 units.
    ///
    /// Raw `SI` from Eqs 3–4 is negative when the deficit is small and the oscillator high
    /// (−0.714 units/min at full capacity at 20:00), which would make sleep deplete the
    /// reservoir. The authors cap the rate above and define 2880 as the maximum, but print
    /// no floor. Off: the literal linear form, with the level free to run outside 0 to 2880.
    public var boundRestoration: Bool = true

    /// Treat inertia as instant when the restoration rate at waking is zero.
    ///
    /// Eq. 5 divides by that rate, so a floored or delayed bout divides by zero. The rate
    /// appears only in the denominator of the exponent, so a lower rate already means
    /// faster dissipation; zero is the continuous limit. Off: no inertia at all in that
    /// case, which is the only other way to avoid the division.
    public var instantInertiaAtZeroIntensity: Bool = true

    /// Hold the circadian phase at the paper's initial value in local time.
    ///
    /// The 2004 paper describes adaptation only in words, and the worked midpoint
    /// algorithm belongs to the earlier patent, which the paper never adopts. There is no
    /// published rule to switch to, so this flag records the assumption rather than
    /// offering an alternative: with it off, the model refuses to run on a history whose
    /// sleep midpoint drifts by more than `phaseDriftToleranceHours`.
    public var holdPhaseFixed: Bool = true

    /// How far the sleep midpoint may drift before a fixed phase is no longer defensible.
    /// Only consulted when `holdPhaseFixed` is false.
    public var phaseDriftToleranceHours: Double = 1.0

    public init() {}

    public static let `default` = SAFTEEstimates()

    /// Every flag off: the printed equations, taken literally. Used to measure the
    /// difference the estimates make, not to make predictions.
    public static var literal: SAFTEEstimates {
        var e = SAFTEEstimates()
        e.boundRestoration = false
        e.instantInertiaAtZeroIntensity = false
        e.holdPhaseFixed = false
        return e
    }

    // The register entries, as SCIENCE.md section 1.1 lists them.

    public static let restorationBounds = Estimate(
        label: "Sleep never empties the reservoir",
        restsOn: "Hursh 2004 equations 2–4, which cap the restoration rate above and define a reservoir of 2880 units, but print no floor",
        range: "Against the printed equation, up to 1.5 points of effectiveness an hour, and only when the reservoir is nearly full",
        section: "4.1.1")

    public static let inertiaLimit = Estimate(
        label: "Grogginess fades at once after a bout that restored nothing",
        restsOn: "The limit of Hursh 2004 equation 5, where a lower restoration rate already means faster dissipation, and Hursh & Balkin p. A58",
        range: "Between 0 and 5 points at a given minute of the first two hours awake",
        section: "4.1.1")

    public static let fixedPhase = Estimate(
        label: "Body clock held at 18:00 local time",
        restsOn: "The initial phase the 2004 paper gives, and a routine that is neither shift work nor travel",
        range: "No difference on a regular schedule; up to about 3 hours of phase after a week of unusual hours",
        section: "4.1.1")

    public static let all: [Estimate] = [restorationBounds, inertiaLimit, fixedPhase]
}
