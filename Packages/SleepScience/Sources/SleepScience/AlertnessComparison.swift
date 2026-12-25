import Foundation

/// Two readings made from the same frozen forecast inputs at rating time.
/// They are raw alertness values. Neither is on the subjective response scale.
public struct AlertnessReading: Sendable, Equatable {
    public let wakingDay: Date
    public let predicted: Double
    public let midpointPrediction: Double?
    public let clockOnly: Double
    public let restedFraction: Double
    public let limitedHistory: Bool

    public init(wakingDay: Date, predicted: Double, clockOnly: Double, restedFraction: Double,
                limitedHistory: Bool, midpointPrediction: Double? = nil) {
        self.midpointPrediction = midpointPrediction
        self.wakingDay = wakingDay
        self.predicted = predicted
        self.clockOnly = clockOnly
        self.restedFraction = restedFraction
        self.limitedHistory = limitedHistory
    }
}

extension DayForecast {
    /// Sample the production model at submission, using only the already available
    /// history. Never query a later sleep log to reconstruct a missing prediction.
    public func checkInReading(at instant: Date, calendar: Calendar) -> AlertnessReading? {
        guard instant >= wake, instant <= bedtime else { return nil }
        let model = ThreeProcessModel(parameters: circadianType == nil ? .published : .typeAdjusted)
        guard let sample = model.predict(input, from: instant, to: instant,
                                         step: DisplayConventions.sampleInterval).first,
              !sample.isAsleep else { return nil }
        // Ingre et al. (2014), Eq 1.7 with the published default phase. No sleep history.
        let clock = model.circadian(clockHours: calendar.decimalHours(of: instant),
                                    acrophase: model.parameters.defaultAcrophaseHours)
        let fraction = RestedPeak.percent(sample.alertness, referencePeak: referencePeak)
        guard sample.alertness.isFinite, clock.isFinite, fraction.isFinite else { return nil }
        let limited = filledNightCount > 0 || confidence == .low || sample.confidence == .low
        // Freeze the alternative now. A later edit must never change either prediction.
        var midpoint: Double?
        if circadianType != nil, !schedule.isDefault {
            var alternative = input
            alternative.acrophaseHours = schedule.acrophaseHours()
            let other = ThreeProcessModel(parameters: .published)
                .predict(alternative, from: instant, to: instant, step: DisplayConventions.sampleInterval).first
            if let other, !other.isAsleep, other.alertness.isFinite { midpoint = other.alertness }
        }
        return AlertnessReading(wakingDay: day, predicted: sample.alertness, clockOnly: clock,
                                restedFraction: fraction, limitedHistory: limited, midpointPrediction: midpoint)
    }
}

/// Descriptive counts, not independent trials or a calibrated accuracy measure.
public struct AlertnessComparison: Sendable {
    public struct Observation: Sendable {
        public let date: Date
        public let zone: String
        public let version: String
        public let rating: Int
        public let reading: AlertnessReading?
        public let targetHours: Double?
        public let allowanceMinutes: Int?

        public init(date: Date, zone: String, version: String, rating: Int, reading: AlertnessReading?,
                    targetHours: Double? = nil, allowanceMinutes: Int? = nil) {
            self.date = date
            self.zone = zone
            self.version = version
            self.rating = rating
            self.reading = reading
            self.targetHours = targetHours
            self.allowanceMinutes = allowanceMinutes
        }
    }

    public struct Counts: Sendable {
        public private(set) var matched = 0
        public private(set) var reversed = 0
        public private(set) var tied = 0

        fileprivate mutating func add(first: Double, second: Double, feltSleepier: Bool) {
            if first == second { tied += 1 }
            else if (second < first) == feltSleepier { matched += 1 }
            else { reversed += 1 }
        }
    }

    public private(set) var ratedType = Counts()
    public private(set) var midpoint = Counts()
    public private(set) var pairedClockDays = 0
    public private(set) var pairedClockLimited = 0
    public var pairedClocks: Int { midpoint.matched + midpoint.reversed + midpoint.tied }

    public private(set) var forecast = Counts()
    public private(set) var clock = Counts()
    public private(set) var missing = 0
    public private(set) var sameRating = 0
    public private(set) var overlapping = 0
    public private(set) var settingsChanges = 0
    public private(set) var limitedPairs = 0
    public private(set) var daysCompared = 0
    public var pairs: Int { forecast.matched + forecast.reversed + forecast.tied }

    public init(_ observations: [Observation]) {
        var last: Observation?
        var dates = Set<Date>()
        var pairedDays = Set<Date>()
        for current in observations.sorted(by: { $0.date < $1.date }) {
            guard let b = current.reading, b.predicted.isFinite, b.clockOnly.isFinite,
                  SleepinessScale.range.contains(current.rating) else {
                missing += 1
                last = nil
                continue
            }
            guard let previous = last, let a = previous.reading, a.wakingDay == b.wakingDay,
                  previous.zone == current.zone, previous.version == current.version else {
                last = current
                continue
            }
            guard previous.targetHours == current.targetHours,
                  previous.allowanceMinutes == current.allowanceMinutes else {
                settingsChanges += 1
                last = current
                continue
            }
            // Retain the earliest report if the recall windows overlap.
            guard current.date.timeIntervalSince(previous.date) >= SleepinessScale.recallInterval else {
                overlapping += 1
                continue
            }
            last = current
            guard current.rating != previous.rating else { sameRating += 1; continue }
            let sleepier = current.rating > previous.rating
            if let first = a.midpointPrediction, let second = b.midpointPrediction,
               first.isFinite, second.isFinite {
                ratedType.add(first: a.predicted, second: b.predicted, feltSleepier: sleepier)
                midpoint.add(first: first, second: second, feltSleepier: sleepier)
                pairedDays.insert(b.wakingDay)
                if a.limitedHistory || b.limitedHistory { pairedClockLimited += 1 }
            }
            forecast.add(first: a.predicted, second: b.predicted, feltSleepier: sleepier)
            clock.add(first: a.clockOnly, second: b.clockOnly, feltSleepier: sleepier)
            if a.limitedHistory || b.limitedHistory { limitedPairs += 1 }
            dates.insert(b.wakingDay)
        }
        pairedClockDays = pairedDays.count
        daysCompared = dates.count
    }
}
