import Foundation
import SwiftData
import SleepScience

/// A sleep episode the app itself recorded: typed by the user, logged by a Shortcuts action or the in-app control,
/// or detected from phone motion. HealthKit data is never copied in here.
@Model
final class SleepEntry {
    enum Status: String, Codable {
        /// Bedtime logged, wake-up not yet.
        case open
        case complete
    }

    var id: UUID
    var start: Date
    var end: Date?
    var originRaw: String
    var statusRaw: String
    var updatedAt: Date
    /// For motion-detected entries: the night's search window had closed, so re-detection leaves it alone.
    var detectionFinal: Bool = false
    /// For motion-detected entries: the bedtime the user tapped for this night, kept for when it is detected again.
    var loggedBedtime: Date?

    init(start: Date, end: Date?, origin: SleepSample.Origin, status: Status, now: Date = .now,
         detectionFinal: Bool = false) {
        id = UUID()
        self.start = start
        self.end = end
        originRaw = origin.rawValue
        statusRaw = status.rawValue
        updatedAt = now
        self.detectionFinal = detectionFinal
    }

    var origin: SleepSample.Origin {
        get { SleepSample.Origin(rawValue: originRaw) ?? .typed }
        set { originRaw = newValue.rawValue }
    }

    /// An unknown stored status (such as the retired "needs review") reads as open, so the stale-bedtime rule
    /// discards it.
    var status: Status {
        get { Status(rawValue: statusRaw) ?? .open }
        set { statusRaw = newValue.rawValue }
    }

    var interval: DateInterval? {
        guard let end, end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}

/// A calendar day stored as components, not an instant, so it stays the same day after travel across time zones.
struct NightKey: Equatable {
    var year: Int
    var month: Int
    var day: Int

    init(_ date: Date, calendar: Calendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        year = c.year ?? 0
        month = c.month ?? 0
        day = c.day ?? 0
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    func date(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day)).map(calendar.startOfDay(for:))
    }
}

/// "No sleep" for the night ending on a calendar day (SCIENCE.md section 3, rule 7): said by the user, or detected
/// from phone motion (section 3.1).
@Model
final class NoSleepMark {
    var year: Int
    var month: Int
    var day: Int
    var isDetected: Bool = false
    /// For detected marks: the night's search window had closed. A provisional mark may still be replaced.
    var detectionFinal: Bool = false

    init(day: Date, calendar: Calendar, isDetected: Bool = false, detectionFinal: Bool = false) {
        let key = NightKey(day, calendar: calendar)
        year = key.year
        month = key.month
        self.day = key.day
        self.isDetected = isDetected
        self.detectionFinal = detectionFinal
    }

    func day(in calendar: Calendar) -> Date? { NightKey(year: year, month: month, day: day).date(in: calendar) }
}

/// A night whose detected result the user removed. Detection never fills it again (SCIENCE.md 3.1, "Corrections");
/// with nothing else recorded it is gap-filled.
@Model
final class DetectionSuppression {
    var year: Int
    var month: Int
    var day: Int

    init(day: Date, calendar: Calendar) {
        let key = NightKey(day, calendar: calendar)
        year = key.year
        month = key.month
        self.day = key.day
    }

    func day(in calendar: Calendar) -> Date? { NightKey(year: year, month: month, day: day).date(in: calendar) }
}

/// A moment the app was opened or left, kept a few days so an evening with the phone lying still isn't read as sleep
/// (SCIENCE.md 3.1, "App use"). Never exported or sent anywhere.
@Model
final class AppUse {
    var at: Date

    init(at: Date) { self.at = at }
}

/// The user's settings. A single row.
@Model
final class AppSettings {
    var sleepNeedHours: Double
    /// The user's own fall-asleep allowance, trimmed from the start of phone-only nights (SCIENCE.md 3.1). Default 0.
    var fallAsleepMinutes: Int = 0
    var lastDetectionRun: Date?
    /// The answer to "morning or evening person?". Nil until answered, or for "Not sure".
    var circadianTypeRaw: String?
    /// The detection rule recent nights were last decided with (NightDetector.ruleVersion).
    var detectionRule: Int = 0

    init(sleepNeedHours: Double = DisplayConventions.defaultSleepNeedHours) {
        self.sleepNeedHours = sleepNeedHours
    }

    var circadianType: IngreCircadianType? {
        get { circadianTypeRaw.flatMap(IngreCircadianType.init) }
        set { circadianTypeRaw = newValue?.rawValue }
    }
}

enum Persistence {
    static let schema = Schema([SleepEntry.self, NoSleepMark.self, DetectionSuppression.self, AppSettings.self, TrackingCheck.self, WakePreference.self, AlertnessCheck.self, AppUse.self,
                                JournalRecord.self, RestSession.self])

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
