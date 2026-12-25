import Foundation

/// Conventions and heuristics the app needs that are **not** published science.
/// Each is defined in docs/SCIENCE.md and must be described as a convention in
/// the in-app "How this is calculated" screen. Published model values live in
/// `ThreeProcessParameters`.
public enum DisplayConventions {
    // MARK: Inputs (SCIENCE.md section 2)

    /// Default sleep need in hours, and the range the user may choose. Convention informed by
    /// Watson 2015 and Hirshkowitz 2015; individual need cannot be measured.
    public static let defaultSleepNeedHours: Double = 8
    public static let sleepNeedRangeHours: ClosedRange<Double> = 6...10

    /// How many check-ins a day to ask for when they are switched on. Three covers morning,
    /// afternoon and evening, which is what telling two candidate body clocks apart needs.
    public static let defaultCheckInsPerDay = 3
    /// Recorded nights the 14-day window must hold before a gap inside it is filled from the
    /// usual night (SCIENCE.md 3.3). A convention, not science: the balance should rest on more
    /// measurement than guesswork. It is the majority that `regularityMinimumDays` and
    /// `shortNightMinimumNights` already ask of the same window.
    public static let debtFillMinimumNights = 7
    /// Window and minimum number of days with data for the habitual schedule.
    public static let habitualWindowDays = 14
    public static let habitualMinimumDays = 5
    /// Habitual schedule assumed with fewer than `habitualMinimumDays` (local clock, hour and minute).
    public static let defaultHabitualOnset = ClockTime(hour: 23, minute: 0)
    public static let defaultHabitualWake = ClockTime(hour: 7, minute: 0)

    // MARK: The cat on Today (section 6)

    /// How settled the cat looks, from 0 sitting up to 1 asleep. A drawing convention: it repeats the predicted level
    /// already on the screen, between the same two guides, and says nothing new. It lies down fully only outside the waking day.
    public static func catRest(alertness: Double, sleepinessThreshold: Double = ThreeProcessParameters.published.sleepinessThreshold,
                               referencePeak: Double, isAsleep: Bool) -> Double {
        guard !isAsleep else { return 1 }
        let level = (alertness - sleepinessThreshold) / max(referencePeak - sleepinessThreshold, 0.001)
        return catDrowsiest * (1 - min(1, max(0, level)))
    }
    /// As low as it sinks while the forecast still has the day going.
    public static let catDrowsiest = 0.7

    // MARK: Sleep data handling (section 3)

    /// Fragments separated by less wake than this are joined into one episode.
    public static let fragmentJoinGap: TimeInterval = 30 * 60
    /// Naps: episodes shorter than this that end within `napEndHours` (local clock). Typed or logged main sleep
    /// shorter than this replaces a detected night only where the two overlap (section 3.1, "Short entries").
    public static let napMaximumDuration: TimeInterval = 3 * 3600
    public static let napEndHours: Range<Int> = 10..<20

    // MARK: Phone-only sources (section 3.1). Display conventions, not a validated sleep-detection method.

    /// Detection for the night ending on day D searches from this time on D−1 …
    public static let detectionSearchStart = ClockTime(hour: 18, minute: 0)
    /// … to this time on D (or now, if earlier). The night's decision is final once this time has passed.
    public static let detectionSearchEnd = ClockTime(hour: 14, minute: 0)
    /// Movement shorter than this between two still stretches is bridged (the phone picked up briefly). A stretch
    /// also counts as ended only once it has been followed by this much movement.
    public static let detectionBridgeGap: TimeInterval = 15 * 60
    /// Diary replay only. van Hees et al. (2018), HDCZA step 8, joins gaps
    /// shorter than 60 minutes on wrist data. Unvalidated on phones.
    static let comparisonBridgeGap: TimeInterval = 60 * 60
    /// Only still blocks longer than this are joined into a stretch, so a phone lying on a table between evening
    /// pickups does not run on into the night. The 30 min block is from van Hees 2018 (HDCZA, step 7), a wrist
    /// method; its use on phone motion is this app's convention. Their 60 min gap is not used: see SCIENCE.md 3.1.
    public static let detectionMinimumBlock: TimeInterval = 30 * 60
    /// The phone counts as still where it was still for more than half of a centred window this long, so a nudge
    /// lasting seconds no longer cuts a night into pieces. van Hees 2018 (HDCZA, steps 3–5) takes a 5 min rolling
    /// median of wrist-angle change. Using that window on phone motion states is this app's convention.
    public static let detectionSmoothingWindow: TimeInterval = 5 * 60
    /// A record with no activity flag counts as still for any step-free stretch at least this long. Apple describes
    /// such records as movement, so this is an assumption of ours, from the owner's own nights (SCIENCE.md 3.1).
    public static let detectionUnclassifiedHold: TimeInterval = 15 * 60
    /// A still stretch must last at least this long to be taken as a night.
    public static let detectionMinimumDuration: TimeInterval = 1 * 3600
    /// Having the app open counts as being up until this long after the usual bedtime, or this long after the night's
    /// start so far. Any later and it reads as a check in the middle of the night (SCIENCE.md 3.1, "App use").
    public static let appUseEveningMargin: TimeInterval = 1 * 3600
    /// The stretch's midpoint must fall from `detectionMidpointFrom` through midnight to before
    /// `detectionMidpointUntil` (local clock).
    public static let detectionMidpointFrom = ClockTime(hour: 22, minute: 0)
    public static let detectionMidpointUntil = ClockTime(hour: 10, minute: 0)
    /// "No sleep detected" needs motion history for at least this share of the search window so far (agreed with
    /// the user 2026-11-13). Below it the night is missing and gap-filled, never read as an all-nighter.
    public static let detectionCoverageThreshold = 0.9
    /// "No sleep detected" becomes provisional this long after habitual wake time on D.
    public static let provisionalNoSleepDelay: TimeInterval = 2 * 3600
    /// Owner-approved stationary exception (2026-12-25, SCIENCE.md 3.1), only in a full slice.
    static let stationaryStepException = 1
    /// Step history reports totals over a range. Slice length agreed with the owner 2026-11-13.
    public static let stepSliceLength: TimeInterval = 5 * 60
    /// A bedtime logged by a Shortcuts action and left open longer than this is discarded in favour of motion
    /// detection, since a missed wake-up is likelier than a sleep this long.
    public static let openEpisodeDiscardThreshold: TimeInterval = 16 * 3600

    // MARK: Model running (section 4)

    /// The simulation starts this many days before the first day displayed.
    public static let warmUpDays = 14

    /// Phase personalisation **heuristic**, not a measured circadian phase (in the spirit of Roenneberg 2003):
    /// p_user = p + (habitual mid-sleep − 03:00), clamped to ±4 h.
    public static let phaseReferenceMidSleep = ClockTime(hour: 3, minute: 0)
    public static let phaseShiftLimitHours: Double = 4

    // MARK: Debt ledger (section 5)

    public static let debtWindowDays = 14
    /// The ledger is capped at half of the window's total need: 14·N/2.
    public static func debtCapHours(sleepNeedHours: Double) -> Double {
        Double(debtWindowDays) * sleepNeedHours / 2
    }

    // MARK: Repeated short nights (section 4.2)

    /// Known nights needed among those shown before the card appears. Fewer would mostly show assumed nights.
    public static let shortNightMinimumNights = 7

    // MARK: Percent of rested peak (section 6)

    /// Upper clamp for now% and today%.
    public static let percentCeiling: Double = 1.05
    /// Length of the rested reference simulation, in days.
    public static let referenceSimulationDays = 14

    // MARK: Events (section 7)

    /// Rolling window for one-shot local notifications, an app convention.
    public static let reminderHorizon: TimeInterval = 48 * 3600

    /// Curve sampling interval for events and display.
    public static let sampleInterval: TimeInterval = 5 * 60
    /// Minimum prominence, in scale units, for a local extremum to count as an event.
    public static let eventProminence: Double = 0.3
    /// A morning peak must occur before this local hour.
    public static let morningPeakBeforeHour = 14
    /// Wind-down prompt lead time before habitual sleep onset (a habit prompt, not a model output).
    public static let windDownLead: TimeInterval = 90 * 60

    // MARK: Other metrics (section 8)

    public static let regularityWindowDays = 14
    public static let regularityMinimumDays = 7

    /// Hours at which the sleep blanket changes to a deeper yarn: under 5, 5 to 6, 6 to 7, 7 to 8, and 8 or more.
    /// A drawing choice. The steps are the same for everyone and don't judge a night against the target.
    public static let blanketHourSteps: [Double] = [5, 6, 7, 8]

    /// Index of the yarn for a night of this length, from 0 for the shortest.
    public static func blanketShade(hours: Double) -> Int {
        blanketHourSteps.count { hours >= $0 }
    }

    /// Nights needed on every weekday before the weekday averages are shown. One night says little about a weekday.
    public static let minimumNightsPerWeekday = 2
}

/// A local wall-clock time of day. Converted to `Date` only through `Calendar`.
public struct ClockTime: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    public var minutesSinceMidnight: Int { hour * 60 + minute }

    /// Hours since midnight as a fraction, for the circadian phase maths only.
    public var decimalHours: Double { Double(minutesSinceMidnight) / 60 }

    public init(minutesSinceMidnight minutes: Int) {
        let m = ((minutes % 1440) + 1440) % 1440
        self.init(hour: m / 60, minute: m % 60)
    }

    /// The local clock time of `date` in `calendar`'s time zone.
    public init(of date: Date, in calendar: Calendar) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }

    /// The first instant at or after `date` showing this clock time in `calendar`. Across a DST gap the
    /// next valid time is used.
    public func nextOccurrence(atOrAfter date: Date, in calendar: Calendar) -> Date? {
        if ClockTime(of: date, in: calendar) == self,
           calendar.component(.second, from: date) == 0 { return date }
        return calendar.nextDate(after: date,
                                 matching: DateComponents(hour: hour, minute: minute, second: 0),
                                 matchingPolicy: .nextTime)
    }

    /// The occurrence of this clock time on the calendar day containing `day`.
    public func on(day: Date, in calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day,
                      matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
    }

    public static func < (lhs: ClockTime, rhs: ClockTime) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }

    public var description: String { String(format: "%02d:%02d", hour, minute) }
}
