import Foundation

public extension Calendar {
    /// The start of another local day in a sleep history. Midnight can be
    /// skipped. Adding one day to a 01:00 day start would carry that hour
    /// into later dates and miss records keyed by their own day starts.
    func startOfDay(offsetBy days: Int, from date: Date) -> Date {
        var day = startOfDay(for: date)
        for _ in 0..<days.magnitude {
            day = days > 0 ? dateInterval(of: .day, for: day)!.end
                           : startOfDay(for: day.addingTimeInterval(-1))
        }
        return day
    }
}

/// One raw sleep-analysis record as the data layer receives it, before merging (SCIENCE.md section 3).
/// HealthKit's asleepUnspecified/Core/Deep/REM all map to `.asleep`.
public struct SleepSample: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case asleep, inBed, awake }

    /// Where a record came from. Ranks the record in merging (SCIENCE.md section 3, rules 5 and 5a, and 3.1).
    public enum Origin: String, Sendable, Hashable, CaseIterable, Codable {
        /// HealthKit, from any app or device. Its `kind` is taken at face value.
        case healthKit
        /// Bedtime and wake-up logged by the app's Shortcuts actions or its in-app control. Time in bed.
        case automation
        /// Detected automatically from the phone's motion and step history. Time in bed.
        case motionDetected
        /// Typed or edited by the user: their stated truth.
        case typed

        /// Phone-only sources record time in bed, not time asleep (section 3.1).
        public var isTimeInBed: Bool { self == .automation || self == .motionDetected }
    }

    public var interval: DateInterval
    public var kind: Kind
    /// Identifier of the recording source (for example a HealthKit source bundle id).
    public var source: String
    /// A `.typed` record counts as sleep whatever its `kind` and overrides everything else for overlapping time.
    /// Phone-only origins count as time in bed whatever their `kind`.
    public var origin: Origin

    public init(interval: DateInterval, kind: Kind, source: String, origin: Origin = .healthKit) {
        self.interval = interval
        self.kind = kind
        self.source = source
        self.origin = origin
    }

    public init(start: Date, end: Date, kind: Kind, source: String, origin: Origin = .healthKit) {
        self.init(interval: DateInterval(start: start, end: max(start, end)), kind: kind, source: source,
                  origin: origin)
    }
}

/// A merged sleep episode: asleep fragments joined across short wakes.
public struct SleepEpisode: Sendable, Hashable {
    public enum Quality: Sendable, Hashable {
        /// From asleep samples.
        case recorded
        /// From time-in-bed records only (HealthKit in-bed or a phone-only source), counted as sleep without
        /// correction. Must be flagged in the UI.
        case estimated
        /// Typed by the user.
        case manual
    }

    /// Time asleep, sorted and non-overlapping. Gaps between fragments are wake shorter than
    /// `DisplayConventions.fragmentJoinGap`.
    public var fragments: [DateInterval]
    public var quality: Quality
    /// Every origin that contributed time to this episode, so the UI can say where it came from.
    public var origins: Set<SleepSample.Origin>

    public init(fragments: [DateInterval], quality: Quality, origins: Set<SleepSample.Origin>) {
        precondition(!fragments.isEmpty, "an episode needs at least one fragment")
        self.fragments = fragments.sorted { $0.start < $1.start }
        self.quality = quality
        self.origins = origins
    }

    public var start: Date { fragments[0].start }
    public var end: Date { fragments[fragments.count - 1].end }
    /// Sum of asleep time, not the episode span.
    public var asleepDuration: TimeInterval { fragments.reduce(0) { $0 + $1.duration } }
    public var span: DateInterval { DateInterval(start: start, end: end) }
}

/// The sleep that belongs to one calendar day: every episode that **ends** on that day in the user's time zone.
public struct SleepDay: Sendable, Hashable {
    /// Start of the calendar day.
    public var day: Date
    public var mainSleep: [SleepEpisode]
    public var naps: [SleepEpisode]
    /// The night ending on this day was not slept (SCIENCE.md section 3, rule 7), said by the user or detected.
    public var noSleepMarked: Bool
    /// The no-sleep marker came from motion detection (section 3.1), not from the user.
    public var noSleepDetected: Bool

    public init(day: Date, mainSleep: [SleepEpisode] = [], naps: [SleepEpisode] = [], noSleepMarked: Bool = false,
                noSleepDetected: Bool = false) {
        self.day = day
        self.mainSleep = mainSleep
        self.naps = naps
        self.noSleepMarked = noSleepMarked || noSleepDetected
        self.noSleepDetected = noSleepDetected
    }

    public var episodes: [SleepEpisode] { (mainSleep + naps).sorted { $0.start < $1.start } }
    /// Anything at all is recorded for this day.
    public var hasData: Bool { !mainSleep.isEmpty || !naps.isEmpty || noSleepMarked }
    /// The night ending on this day is known: main sleep was recorded, or the user said they did not sleep.
    /// A day with only naps does not know its night (rule 8).
    public var hasNightData: Bool { !mainSleep.isEmpty || noSleepMarked }
    /// Total time asleep, naps included.
    public var totalSleep: TimeInterval { episodes.reduce(0) { $0 + $1.asleepDuration } }
    public var containsEstimatedSleep: Bool { episodes.contains { $0.quality == .estimated } }
}

/// Whether an output rests on real data or on assumptions (filled nights, default schedule, gaps).
public enum Confidence: Sendable, Hashable, Comparable {
    case low
    case normal
}
