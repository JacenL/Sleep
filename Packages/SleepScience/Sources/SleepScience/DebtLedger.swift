import Foundation

/// The sleep-debt ledger: a transparent **convention**, not a published formula (SCIENCE.md section 5).
///
///     debt_0 = 0                                   (14 days before today)
///     debt_d = clamp(debt_{d−1} + (N − sleep_d), 0, 14·N/2)
///
/// Days whose night is unknown (no data, or naps only) are skipped (debt unchanged), except a gap between recorded
/// nights when the caller switches that estimate on (SCIENCE.md 3.3). A night marked "I didn't sleep" counts, with
/// that day's naps as its only sleep.
public struct DebtLedger: Sendable, Hashable {
    public struct Entry: Sendable, Hashable {
        public var day: Date
        /// Total time asleep on episodes ending that day, in hours; nil when the day's night is unknown.
        public var sleepHours: Double?
        /// Change applied to the balance that day, in hours, after clamping.
        public var change: Double
        /// Balance at the end of the day, in hours.
        public var balanceHours: Double
        public var containsEstimatedSleep: Bool
        /// The detector, rather than a person, recorded zero overnight sleep. Naps still count.
        public var noSleepDetected: Bool = false
        /// This day's night was unknown and was filled with the person's usual night
        /// (SCIENCE.md 3.3). The balance it produces is as uncertain as the fill.
        public var filledFromUsualNight: Bool = false
    }

    /// Oldest first, ending with today.
    public var entries: [Entry]
    public var sleepNeedHours: Double

    public var balanceHours: Double { entries.last?.balanceHours ?? 0 }
    /// Days whose night nobody knows, whether the ledger left them out or filled them in.
    public var daysWithoutData: Int { entries.filter { $0.sleepHours == nil || $0.filledFromUsualNight }.count }
    /// Low when any day in the window has no data.
    public var confidence: Confidence { daysWithoutData > 0 ? .low : .normal }

    /// The ledger for the window ending on `today`. `days` may cover any range; days outside the window are ignored.
    /// `estimates` decides whether a detected interval counts as time in bed or as the time asleep estimated from
    /// it (SCIENCE.md 3.2). The default is off, for published behaviour; the app passes `SleepEstimates.live`.
    /// `observedHours` is the usual time asleep from `HabitualSchedule`, made with the same estimates. It is used
    /// only to fill a night nobody knows, and only with the estimate switched on (SCIENCE.md 3.3).
    public static func compute(days: [SleepDay], today: Date, sleepNeedHours: Double,
                               calendar: Calendar, estimates: SleepEstimates = .off,
                               fallAsleepAllowance: TimeInterval = 0,
                               observedHours: Double? = nil) -> DebtLedger {
        let window = DisplayConventions.debtWindowDays
        let lastDay = calendar.startOfDay(for: today)
        let firstDay = calendar.startOfDay(offsetBy: 1 - window, from: lastDay)
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        let cap = DisplayConventions.debtCapHours(sleepNeedHours: sleepNeedHours)

        var entries: [Entry] = []
        // Only a gap between nights we know is a missing observation. A day before the first one
        // is simply outside what the app has ever seen, and inventing a night there would extend
        // the history backwards. A day after the last one may be a night that hasn't happened yet:
        // filling it added debt at midnight for a night still to come (SCIENCE.md 3.3).
        // Both judged on the window the balance covers, not on the whole history given.
        let inWindow = days.filter { $0.day >= firstDay && $0.day <= lastDay && $0.hasNightData }
        let firstKnownDay = inWindow.map(\.day).min()
        let lastKnownDay = inWindow.map(\.day).max()
        // And only while the window is mostly measured, so the balance is never mostly guesswork.
        let mayFill = inWindow.count >= DisplayConventions.debtFillMinimumNights
        var balance = 0.0
        var day = firstDay
        while day <= lastDay {
            let record = byDay[day]
            if let record, record.hasNightData {
                let sleep = estimates.asleepSeconds(of: record, alreadyTrimmed: fallAsleepAllowance) / 3600
                let next = min(max(balance + (sleepNeedHours - sleep), 0), cap)
                entries.append(Entry(day: day, sleepHours: sleep, change: next - balance, balanceHours: next,
                                     containsEstimatedSleep: record.containsEstimatedSleep, noSleepDetected: record.noSleepDetected))
                balance = next
            } else if estimates.fillUnknownWithObserved, mayFill, let observed = observedHours, observed > 0,
                      let first = firstKnownDay, day > first, let last = lastKnownDay, day < last {
                // The model already assumes a usual night here (SleepHistory). Leaving the ledger
                // alone made the two disagree: the curve slept, the debt did not move.
                // Already time asleep, so the ratio isn't applied again. A nap that day is known sleep.
                let naps = record?.naps.reduce(0.0) { $0 + $1.asleepDuration } ?? 0
                let slept = observed + naps / 3600
                let next = min(max(balance + (sleepNeedHours - slept), 0), cap)
                entries.append(Entry(day: day, sleepHours: slept, change: next - balance, balanceHours: next,
                                     containsEstimatedSleep: true, filledFromUsualNight: true))
                balance = next
            } else {
                entries.append(Entry(day: day, sleepHours: nil, change: 0, balanceHours: balance,
                                     containsEstimatedSleep: false))
            }
            day = calendar.startOfDay(offsetBy: 1, from: day)
        }
        return DebtLedger(entries: entries, sleepNeedHours: sleepNeedHours)
    }
}
