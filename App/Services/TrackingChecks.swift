import Foundation
import Observation
import SleepScience
import SwiftData

/// An expressly saved diary comparison, separate from all inputs to the sleep store.
/// Keep the result, not the raw sensor stream. Preserve local dates across travel.
@Model
final class TrackingCheck {
    @Attribute(.unique) var nightID: String
    var day: Date
    var zone: String
    var diaryStart: Date?
    var diaryEnd: Date?
    var phoneStart: Date?
    var phoneEnd: Date?
    var detectedZero: Bool
    // Nil flag means the check predates paired replays. False without
    // endpoints is a replay that ran and returned no estimate.
    var under60Start: Date?
    var under60End: Date?
    var under60Zero: Bool?

    init(day: Date, calendar: Calendar, diary: DateInterval?, standard: NightDetection, longerGap: NightDetection) {
        self.day = calendar.startOfDay(for: day)
        zone = calendar.timeZone.identifier
        nightID = Self.key(day, calendar: calendar)
        diaryStart = diary?.start
        diaryEnd = diary?.end
        detectedZero = false
        switch standard {
        case .night(let span):
            phoneStart = span.start
            phoneEnd = span.end
        case .noSleep: detectedZero = true
        case .undecided: break
        }
        switch longerGap {
        case .night(let span):
            under60Start = span.start
            under60End = span.end
            under60Zero = false
        case .noSleep: under60Zero = true
        case .undecided: under60Zero = false
        }
    }

    static func key(_ day: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let key = NightKey(day, calendar: gregorian)
        return String(format: "%04d-%02d-%02d", key.year, key.month, key.day)
    }

    var diary: DateInterval? {
        guard let diaryStart, let diaryEnd else { return nil }
        return DateInterval(start: diaryStart, end: diaryEnd)
    }

    var phone: NightComparison.Outcome {
        if let phoneStart, let phoneEnd {
            return .interval(DateInterval(start: phoneStart, end: phoneEnd))
        }
        return detectedZero ? .zero : .missing
    }

    var longerGap: NightComparison.Outcome? {
        guard let under60Zero else { return nil }
        if let under60Start, let under60End {
            return .interval(DateInterval(start: under60Start, end: under60End))
        }
        return under60Zero ? .zero : .missing
    }

    var calendar: Calendar {
        var result = Calendar.current
        result.timeZone = TimeZone(identifier: zone) ?? .current
        return result
    }
}

@Observable @MainActor
final class TrackingChecks {
    enum Failure: LocalizedError, Equatable {
        case unavailable, outsideHistory, duplicate, wrongDates

        var errorDescription: String? {
            switch self {
            case .unavailable: "Phone motion history is unavailable. Check Motion & Fitness access for Sleep."
            case .outsideHistory: "Choose a completed night within the available motion history."
            case .duplicate: "This night already has a comparison. Tap it to change the diary times."
            case .wrongDates: "Choose a bedtime before your rise time and a rise time on the selected date."
            }
        }
    }

    private let provider: any MotionHistoryProvider
    private let context: ModelContext
    let calendar: Calendar
    private(set) var checks: [TrackingCheck] = []

    init(environment: AppEnvironment, calendar: Calendar = .current) {
        provider = environment.motion
        // Isolate comparison saves and rollbacks from unrelated sleep edits.
        context = ModelContext(environment.container)
        context.autosaveEnabled = false
        self.calendar = calendar
    }

    func load() throws {
        checks = try context.fetch(FetchDescriptor<TrackingCheck>(sortBy: [SortDescriptor(\.day, order: .reverse)]))
    }

    var comparison: NightComparison {
        var result = NightComparison()
        for check in checks { result.add(diary: check.diary, phone: check.phone) }
        return result
    }

    var interruptions: InterruptionComparison {
        var result = InterruptionComparison()
        for check in checks {
            result.add(diary: check.diary, standard: check.phone, longerGap: check.longerGap)
        }
        return result
    }

    /// Only offer entire search windows within the motion provider's history.
    func completedNights(now: Date) -> [Date] {
        let day = calendar.startOfDay(for: now)
        let earliest = now.addingTimeInterval(-Double(NightDetectionService.historyDays) * 86400)
        return (0..<NightDetectionService.historyDays).compactMap { offset in
            let date = calendar.startOfDay(offsetBy: -offset, from: day)
            guard let window = NightDetector.window(forNightEndingOn: date, calendar: calendar),
                  window.start >= earliest, window.end <= now else { return nil }
            return date
        }
    }

    func availableNights(now: Date) -> [Date] {
        let used = Set(checks.map(\.nightID))
        return completedNights(now: now).filter { !used.contains(TrackingCheck.key($0, calendar: calendar)) }
    }

    func save(day: Date, diary: DateInterval?, editing: TrackingCheck? = nil, now: Date = .now) async throws {
        let local = editing?.calendar ?? calendar
        let night = local.startOfDay(for: editing?.day ?? day)
        if let diary {
            let previous = local.startOfDay(offsetBy: -1, from: night)
            guard diary.start >= previous, diary.duration > 0, diary.end <= now,
                  local.isDate(diary.end, inSameDayAs: night) else { throw Failure.wrongDates }
        }
        if let editing {
            editing.diaryStart = diary?.start
            editing.diaryEnd = diary?.end
            try commit()
            return
        }
        guard completedNights(now: now).contains(night),
              let window = NightDetector.window(forNightEndingOn: night, calendar: local) else {
            throw Failure.outsideHistory
        }
        let key = TrackingCheck.key(night, calendar: local)
        guard !checks.contains(where: { $0.nightID == key }) else { throw Failure.duplicate }
        guard provider.mayRead else { throw Failure.unavailable }
        let activity = try await provider.activity(from: window.start, to: window.end)
        guard provider.mayRead else { throw Failure.unavailable }
        try Task.checkCancellation()
        let steps = activity.isEmpty ? [] : try await provider.steps(in: window)
        try Task.checkCancellation()
        guard provider.mayRead else { throw Failure.unavailable }
        guard let result = NightDetector.replay(nightEndingOn: night, activity: activity, steps: steps,
                                                now: now, calendar: local) else { throw Failure.outsideHistory }
        try load()
        guard !checks.contains(where: { $0.nightID == key }) else { throw Failure.duplicate }
        context.insert(TrackingCheck(day: night, calendar: local, diary: diary,
                                     standard: result.standard, longerGap: result.longerGap))
        try commit()
    }

    func remove(_ check: TrackingCheck) throws {
        context.delete(check)
        try commit()
    }

    private func commit() throws {
        do { try context.save() }
        catch { context.rollback(); throw error }
        try load()
    }
}
