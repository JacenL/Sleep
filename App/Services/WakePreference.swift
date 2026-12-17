import Foundation
import SwiftData
import SleepScience

/// Stored independently of the sleep log. Positive keys represent weekdays.
/// Zero is a fixed default, -1 is a fallback when recent history is sparse.
/// Local clock minutes preserve the chosen wall time when the owner travels.
@Model
final class WakePreference {
    @Attribute(.unique) var weekday: Int
    var minutes: Int

    init(weekday: Int, time: ClockTime) {
        self.weekday = weekday
        minutes = time.minutesSinceMidnight
    }
}

/// The setup answers that change the forecast.
struct SetupAnswers: Equatable {
    var targetHours = DisplayConventions.defaultSleepNeedHours
    var fallAsleepMinutes = 0
    var circadianType: IngreCircadianType?
}

extension AppEnvironment {
    static let setupOfferedKey = "setupOffered"

    func wakePreferences() throws -> SleepPlan.Preferences {
        let context = ModelContext(container)
        let rows = try context.fetch(FetchDescriptor<WakePreference>())
        var preferences = SleepPlan.Preferences()
        for row in rows {
            let time = ClockTime(minutesSinceMidnight: row.minutes)
            if row.weekday == 0 { preferences.fixedWake = time }
            else if row.weekday == -1 { preferences.usualWake = time }
            else { preferences.weekdayWakes[row.weekday] = time }
        }
        return preferences
    }

    /// Commit both setup choices together. Save any pending, unrelated edits
    /// before the rollback boundary. Nothing suspends until the save is done.
    func saveWakePreferences(_ preferences: SleepPlan.Preferences, answers: SetupAnswers? = nil) throws {
        let context = container.mainContext
        if context.hasChanges { try context.save() }
        do {
            try updateWakePreferences(preferences, in: context)
            if let answers {
                let existing = try context.fetch(FetchDescriptor<AppSettings>()).first
                let settings = existing ?? AppSettings()
                if existing == nil { context.insert(settings) }
                settings.sleepNeedHours = answers.targetHours
                settings.fallAsleepMinutes = answers.fallAsleepMinutes
                settings.circadianType = answers.circadianType
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func updateWakePreferences(_ preferences: SleepPlan.Preferences, in context: ModelContext) throws {
        var times = preferences.weekdayWakes
        times[0] = preferences.fixedWake
        times[-1] = preferences.usualWake
        for row in try context.fetch(FetchDescriptor<WakePreference>()) {
            if let time = times.removeValue(forKey: row.weekday) {
                row.minutes = time.minutesSinceMidnight
            } else {
                context.delete(row)
            }
        }
        for (day, time) in times { context.insert(WakePreference(weekday: day, time: time)) }
    }
}
