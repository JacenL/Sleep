import Foundation
import Observation
import SleepScience
import SwiftData

/// Local, point-in-time observations. No sleep intervals or raw motion are copied.
/// A rating without a contemporaneous forecast stays unpaired permanently.
@Model
final class AlertnessCheck {
    var recordedAt: Date
    var zone: String
    var modelVersion: String
    var rating: Int
    var targetHours: Double?
    var allowanceMinutes: Int?
    var wakingDay: Date?
    var rawAlertness: Double?
    var midpointPrediction: Double?
    var clockOnly: Double?
    var restedFraction: Double?
    var limitedHistory: Bool

    init(date: Date, calendar: Calendar, rating: Int, reading: AlertnessReading?, plan: SleepPlan?,
         circadianType: IngreCircadianType? = nil) {
        recordedAt = date
        zone = calendar.timeZone.identifier
        // Keep comparisons within the same history initialization rules.
        // Existing frozen predictions keep their original version.
        // A different answer is a different curve, so its ratings are compared only with each other.
        // v1.2 predicts with the estimates behind the curve on screen (SCIENCE.md 3.2, 3.3). v1.1 left them out.
        modelVersion = "tpm-v1.2" + (circadianType.map { "-" + $0.rawValue } ?? "")
        self.rating = rating
        targetHours = reading == nil ? nil : plan?.targetHours
        allowanceMinutes = reading == nil ? nil : plan?.allowanceMinutes
        wakingDay = reading?.wakingDay
        rawAlertness = reading?.predicted
        midpointPrediction = reading?.midpointPrediction
        clockOnly = reading?.clockOnly
        restedFraction = reading?.restedFraction
        limitedHistory = reading?.limitedHistory ?? false
    }

    var observation: AlertnessComparison.Observation {
        var reading: AlertnessReading?
        if let wakingDay, let rawAlertness, let clockOnly, let restedFraction {
            reading = AlertnessReading(wakingDay: wakingDay, predicted: rawAlertness, clockOnly: clockOnly,
                                       restedFraction: restedFraction, limitedHistory: limitedHistory, midpointPrediction: midpointPrediction)
        }
        return .init(date: recordedAt, zone: zone, version: modelVersion, rating: rating, reading: reading,
                     targetHours: targetHours, allowanceMinutes: allowanceMinutes)
    }
}

@MainActor @Observable
final class AlertnessChecks {
    enum Failure: LocalizedError {
        case invalidRating
        var errorDescription: String? { "Choose a rating from 1 to 9." }
    }

    private let context: ModelContext
    private let manual: ManualSleepStore
    private(set) var entries: [AlertnessCheck] = []
    private(set) var summary = AlertnessComparison([])

    init(environment: AppEnvironment) {
        context = ModelContext(environment.container)
        context.autosaveEnabled = false
        manual = environment.manual
    }

    func load() throws {
        let rows = try context.fetch(FetchDescriptor<AlertnessCheck>(sortBy: [SortDescriptor(\.recordedAt, order: .reverse)]))
        update(rows)
    }

    func save(rating: Int, snapshot: Dashboard.Snapshot?, now: Date = .now, calendar: Calendar = .current) throws {
        guard SleepinessScale.range.contains(rating) else { throw Failure.invalidRating }
        var reading: AlertnessReading?
        // On return from the background the previous snapshot can still be visible.
        // An unpaired report is more useful than matching a stale day or time zone.
        // Open bedtimes aren't finished intervals in the forecast. A Shortcut
        // may also have opened one since refresh. Preserve the rating either way.
        // The same goes for sleep added, edited or deleted since the curve was drawn.
        if let snapshot, snapshot.zone == calendar.timeZone,
           (0...SleepinessScale.recallInterval).contains(now.timeIntervalSince(snapshot.createdAt)),
           snapshot.handChanges == nil || snapshot.handChanges == manual.handChanges,
           (try? manual.openEntry() == nil) == true {
            reading = snapshot.forecast?.checkInReading(at: now, calendar: calendar)
        }
        let check = AlertnessCheck(date: now, calendar: calendar, rating: rating, reading: reading, plan: snapshot?.plan,
                                   circadianType: reading == nil ? nil : snapshot?.forecast?.circadianType)
        context.insert(check)
        try commit()
        update([check] + entries)
    }

    func remove(_ entry: AlertnessCheck) throws {
        let remaining = entries.filter { $0 !== entry }
        context.delete(entry)
        try commit()
        update(remaining)
    }

    private func update(_ rows: [AlertnessCheck]) {
        entries = rows
        summary = AlertnessComparison(rows.map(\.observation))
    }

    private func commit() throws {
        do { try context.save() }
        catch { context.rollback(); throw error }
    }
}

#if DEBUG
extension AppEnvironment {
    /// Synthetic check-ins for previews and simulator screenshots, on an in-memory store only.
    static func previewWithCheckIns() -> AppEnvironment {
        let environment = AppEnvironment.preview(.regular)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let fixture = FixtureSleepStore(.regular, endingOn: today, calendar: calendar)
        let records = fixture.allRecords()
        let model = AlertnessChecks(environment: environment)
        for (offset, hour, rating) in [(-2, 8, 5), (-2, 14, 3), (-2, 19, 4),
                                       (-1, 9, 3), (-1, 13, 5), (-1, 17, 2), (-1, 21, 7)] {
            let day = calendar.date(byAdding: .day, value: offset, to: today)!
            let instant = ClockTime(hour: hour, minute: 0).on(day: day, in: calendar)!
            let history = SleepHistoryView(records: records, firstDay: calendar.date(byAdding: .day, value: -20, to: day)!,
                                           lastDay: day, calendar: calendar)
            let snapshot = Dashboard.Snapshot(history, need: 8, now: instant, calendar: calendar, circadianType: .evening)
            try? model.save(rating: rating, snapshot: snapshot, now: instant, calendar: calendar)
        }
        return environment
    }
}
#endif
