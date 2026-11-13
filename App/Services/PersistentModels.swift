import Foundation
import SwiftData
import SleepScience

/// A sleep episode the app itself recorded: typed by the user, logged by a Shortcuts action or the in-app button,
/// or a confirmed motion suggestion. HealthKit data is never copied in here.
@Model
final class SleepEntry {
    enum Status: String, Codable {
        /// Bedtime logged, wake-up not yet.
        case open
        case complete
        /// An open bedtime that ran implausibly long. Not counted until the user confirms or edits it.
        case needsReview
    }

    var id: UUID
    var start: Date
    var end: Date?
    var originRaw: String
    var statusRaw: String
    var updatedAt: Date

    init(start: Date, end: Date?, origin: SleepSample.Origin, status: Status, now: Date = .now) {
        id = UUID()
        self.start = start
        self.end = end
        originRaw = origin.rawValue
        statusRaw = status.rawValue
        updatedAt = now
    }

    var origin: SleepSample.Origin {
        get { SleepSample.Origin(rawValue: originRaw) ?? .typed }
        set { originRaw = newValue.rawValue }
    }

    var status: Status {
        get { Status(rawValue: statusRaw) ?? .needsReview }
        set { statusRaw = newValue.rawValue }
    }

    var interval: DateInterval? {
        guard let end, end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}

/// "I didn't sleep" for the night ending on a calendar day (SCIENCE.md section 3, rule 7). Stored as calendar
/// components, not an instant, so the day stays the same day after travel across time zones.
@Model
final class NoSleepMark {
    var year: Int
    var month: Int
    var day: Int

    init(day: Date, calendar: Calendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        year = c.year ?? 0
        month = c.month ?? 0
        self.day = c.day ?? 0
    }

    func day(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day)).map(calendar.startOfDay(for:))
    }
}

/// A candidate night from phone motion, kept apart from sleep entries until the user acts on it
/// (SCIENCE.md section 3.1). Never fed to the model while pending.
@Model
final class MotionSuggestion {
    enum Status: String, Codable { case pending, confirmed, dismissed }

    var start: Date
    var end: Date
    var statusRaw: String

    init(interval: DateInterval) {
        start = interval.start
        end = interval.end
        statusRaw = Status.pending.rawValue
    }

    var status: Status {
        get { Status(rawValue: statusRaw) ?? .dismissed }
        set { statusRaw = newValue.rawValue }
    }

    var interval: DateInterval { DateInterval(start: start, end: max(start, end)) }
}

/// The user's settings. A single row.
@Model
final class AppSettings {
    var sleepNeedHours: Double
    var motionSuggestionsEnabled: Bool

    init(sleepNeedHours: Double = DisplayConventions.defaultSleepNeedHours, motionSuggestionsEnabled: Bool = false) {
        self.sleepNeedHours = sleepNeedHours
        self.motionSuggestionsEnabled = motionSuggestionsEnabled
    }
}

enum Persistence {
    static let schema = Schema([SleepEntry.self, NoSleepMark.self, MotionSuggestion.self, AppSettings.self])

    /// The app's on-disk store. Shared by the app and its App Intents, which run in the same process.
    @MainActor static let shared: ModelContainer = {
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        } catch {
            fatalError("Could not open the sleep database: \(error)")
        }
    }()

    static func inMemory() -> ModelContainer {
        // An in-memory container only fails on a schema error, which tests and previews should surface loudly.
        try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}
