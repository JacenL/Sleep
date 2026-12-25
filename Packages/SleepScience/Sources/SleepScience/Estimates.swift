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

/// The bridge from what the phone records to what every model and the sleep need are about
/// (docs/SCIENCE.md section 3.2).
///
/// Automatic sources record time in bed, or something close to it. Sleep need, the debt ledger
/// and the three-process model's recovery are all about time asleep. Counting one as the other
/// overstates sleep by roughly a tenth of every night.
public struct SleepEstimates: Sendable, Equatable {
    /// Apply the estimate at all. False in `off`, true in `live` (SCIENCE.md 3.2).
    public var applyEfficiency: Bool = false

    /// Fill a night with no data with what the person usually sleeps, rather than with their
    /// sleep target (SCIENCE.md 3.3). False in `off`, true in `live`.
    public var fillUnknownWithObserved: Bool = false

    /// Pooled sleep efficiency of healthy adults, as a fraction of time in bed.
    /// Boulos et al., Lancet Respir Med 2019;7(6):533–543, Table 2, whole sample:
    /// 85.7% (95% CI 84.8–86.6), from 147 control groups.
    public var efficiency: Double = 0.857
    /// The same table's 18–34 band, 89.0% (88.0–90.0). Not the default: the app does not ask
    /// the owner's age and has no published reason to (SCIENCE.md 3.2).
    public static let efficiencyYoungAdults: Double = 0.890
    /// The confidence interval of the default, for the range the UI must show.
    public static let efficiencyInterval: ClosedRange<Double> = 0.848...0.866

    /// Pooled sleep onset latency, in seconds. Boulos 2019 Table 3, whole sample:
    /// 15.4 min (14.2–16.7). Used as a cross-check on `efficiency`, not applied separately,
    /// and distinct from the owner's own fall-asleep allowance, which is a setting.
    public static let onsetLatency: TimeInterval = 15.4 * 60
    /// Pooled wake after sleep onset, in seconds. Boulos 2019 Table 2, whole sample:
    /// 48.2 min (43.8–52.6).
    public static let wakeAfterOnset: TimeInterval = 48.2 * 60

    public init() {}

    /// Nothing estimated: an interval counts as sleep for its whole length, and a night nobody
    /// knows keeps the sleep target. The parameter default everywhere, so a caller that must not
    /// estimate says nothing: McCauley's model, which is calibrated in time in bed, and the
    /// rested reference of section 6, where sleeping the target *is* the definition of rested.
    public static let off = SleepEstimates()

    /// What the app runs with. The owner chose both estimates on 2026-12-22, after seeing what
    /// each does to the debt (SCIENCE.md 3.2, 3.3). App call sites pass this explicitly, so that
    /// switching an estimate on stays a visible change here rather than a quiet new default.
    public static var live: SleepEstimates {
        var estimates = SleepEstimates()
        estimates.applyEfficiency = true
        estimates.fillUnknownWithObserved = true
        return estimates
    }

    /// The length to assume for a night with no data: what they usually sleep when the estimate
    /// is on, otherwise the target (SCIENCE.md 3.3).
    public func fillHours(target: Double, observed: Double?) -> Double {
        guard fillUnknownWithObserved, let observed, observed > 0 else { return target }
        return observed
    }

    public static let unknownNightFill = Estimate(
        label: "A night with no data is filled with your usual night",
        restsOn: "The median time asleep over up to 14 of the latest recorded nights, which is this person's own data rather than their target",
        range: "The difference between the target and the median; nothing at all when they coincide, and the whole gap when they do not",
        section: "3.3")

    /// The part of `interval` estimated to be sleep: its duration times the efficiency, keeping
    /// the observed wake and moving the onset later (SCIENCE.md 3.2, "Why anchored at wake").
    /// Returns the interval unchanged while the estimate is off.
    public func asleep(inBed interval: DateInterval) -> DateInterval {
        guard applyEfficiency, efficiency > 0, efficiency < 1 else { return interval }
        return DateInterval(start: interval.end.addingTimeInterval(-interval.duration * efficiency),
                            end: interval.end)
    }

    /// The same for a whole history, each interval separately.
    public func asleep(inBed intervals: [DateInterval]) -> [DateInterval] {
        intervals.map { asleep(inBed: $0) }
    }

    /// One episode's fragments trimmed to the estimated time asleep, keeping the observed end.
    ///
    /// Applied only to `.estimated` episodes: a typed entry is the user's stated sleep
    /// (SCIENCE.md section 3, rule 5), and `.recorded` time is already asleep time from a
    /// wearable. Naps keep their length too — Boulos 2019 pools whole nights, and nothing there
    /// supports the same ratio for a 20-minute nap.
    /// `alreadyTrimmed` is the user's own fall-asleep allowance, which `EpisodeMerger` has already
    /// taken off the start of every phone-only record. That time was still time in bed, so it is
    /// added back before the ratio is applied and the estimate never charges for it twice. The
    /// result is never longer than the episode: a generous allowance simply leaves nothing to do.
    public func asleepMainSleep(_ episode: SleepEpisode, alreadyTrimmed: TimeInterval = 0) -> SleepEpisode {
        guard applyEfficiency, episode.quality == .estimated, efficiency > 0, efficiency < 1 else {
            return episode
        }
        let inBed = episode.asleepDuration + max(0, alreadyTrimmed)
        var remaining = min(inBed * efficiency, episode.asleepDuration)
        var kept: [DateInterval] = []
        for fragment in episode.fragments.reversed() {
            if remaining <= 0 { break }
            if fragment.duration <= remaining {
                kept.append(fragment)
                remaining -= fragment.duration
            } else {
                kept.append(DateInterval(start: fragment.end.addingTimeInterval(-remaining), end: fragment.end))
                remaining = 0
            }
        }
        guard !kept.isEmpty else { return episode }
        return SleepEpisode(fragments: kept.reversed(), quality: episode.quality, origins: episode.origins)
    }

    /// A day's sleep in seconds with the estimate applied to its main sleep, naps unchanged.
    public func asleepSeconds(of day: SleepDay, alreadyTrimmed: TimeInterval = 0) -> TimeInterval {
        let night = day.mainSleep.reduce(0.0) {
            $0 + asleepMainSleep($1, alreadyTrimmed: alreadyTrimmed).asleepDuration
        }
        let naps = day.naps.reduce(0.0) { $0 + $1.asleepDuration }
        return night + naps
    }

    /// The main sleep of a day as time asleep, for showing beside the recorded night. Naps are
    /// left out, so it answers "how much of last night was sleep" and nothing else.
    public func asleepMainSleepSeconds(of day: SleepDay, alreadyTrimmed: TimeInterval = 0) -> TimeInterval {
        day.mainSleep.reduce(0.0) { $0 + asleepMainSleep($1, alreadyTrimmed: alreadyTrimmed).asleepDuration }
    }

    public static let timeAsleep = Estimate(
        label: "Time asleep, estimated from time in bed",
        restsOn: "Boulos 2019, a meta-analysis of 169 polysomnography studies of 5273 healthy adults, whose pooled sleep efficiency is 85.7%",
        range: "6 h 45 m to 7 h 10 m asleep for 8 hours in bed",
        section: "3.2")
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

/// Owner-approved scale transfers. Derivation and sensitivity in SCIENCE.md 4.W.
public struct ShortTermEstimates: Sendable, Equatable {
    public var waking: Bool
    public var caffeine: Bool
    public let doses: [CaffeineIntake]
    public let skipped: Int
    public static let off = Self(waking: false, caffeine: false)
    public static let horizon: TimeInterval = 24 * 3600
    // Fig 5, lower bar ~1 KSS (range ~1–3.3), with a conservative nap eligibility rule.
    private static let wakePenalty = 1.0
    static let minimumSleep: TimeInterval = 30 * 60
    // Åkerstedt 2008 discussion. Using the fitted slope (0.37) would increase both effects.
    private static let slope = 0.6
    // Coffee crossover, hours 3 and 4. Limit the entire dose train to the larger contrast.
    private static let anchor = 1.25
    private static let ceiling = 1.92
    private static let model = UnifiedPerformanceModel()
    private static let reference: Double = {
        let dose = CaffeineIntake(time: .distantPast, milligrams: 80)
        return 1 - model.caffeineFactor(at: dose.time.addingTimeInterval(3600), doses: [dose])
    }()

    public init(waking: Bool = true, caffeine: Bool = true, doses: [CaffeineIntake] = [], unknown: Int = 0) {
        self.waking = waking
        self.caffeine = caffeine
        self.doses = doses.filter { $0.milligrams > 0 && $0.milligrams <= 600 }
        skipped = unknown + doses.count - self.doses.count
    }

    func benefit(at time: Date) -> Double {
        guard caffeine, !doses.isEmpty else { return 0 }
        let recent = doses.filter { (0..<Self.horizon).contains(time.timeIntervalSince($0.time)) }
        let response = 1 - Self.model.caffeineFactor(at: time, doses: recent)
        return min(Self.ceiling, Self.anchor * response / Self.reference) / Self.slope
    }

    func inertia(at time: Date, since wake: Date) -> Double {
        guard waking, time >= wake else { return 0 }
        return -Self.wakePenalty / Self.slope * exp(-time.timeIntervalSince(wake) / WakeParameters.timeConstant)
    }
}
