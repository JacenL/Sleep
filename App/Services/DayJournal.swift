import Foundation
import SleepScience
import SwiftData

/// Something the user noted about a day that is not sleep the model can use: a nap with no time, or an activity.
/// A nap note has only a civil date, so no invented time can reach the sleep log or the CSV.
@Model
final class JournalRecord {
    var id: UUID
    var year: Int
    var month: Int
    var day: Int
    var minutes: Int?
    var caffeineMG: Int?
    var eventRaw: String?
    var time: Date?

    init(id: UUID = UUID(), event: DayEventKind, at time: Date, calendar: Calendar) {
        self.id = id
        let key = NightKey(time, calendar: calendar)
        year = key.year
        month = key.month
        day = key.day
        eventRaw = event.rawValue
        self.time = time
    }

    init(id: UUID = UUID(), nap key: NightKey, minutes: Int) {
        self.id = id
        year = key.year
        month = key.month
        day = key.day
        self.minutes = minutes
    }

    var key: NightKey { NightKey(year: year, month: month, day: day) }

    enum Content: Equatable {
        case nap(minutes: Int)
        case activity(DayEventKind, at: Date)
    }

    /// Nil when the stored values make neither kind of note. Such a row is shown as unreadable, never guessed at.
    var content: Content? {
        if let eventRaw {
            guard minutes == nil, let time, let kind = DayEventKind(rawValue: eventRaw) else { return nil }
            return .activity(kind, at: time)
        }
        guard time == nil, let minutes, NapDraft.lengths.contains(minutes) else { return nil }
        return .nap(minutes: minutes)
    }
}

/// What the nap form holds until it is saved.
struct NapDraft {
    enum Timing: String, CaseIterable {
        case unknown = "Length only"
        case now = "Just woke"
        case earlier = "Pick time"
    }

    /// The note being edited, if any.
    let noteID: UUID?
    /// Given to the note this form saves, so saving the same form twice can't make two.
    let newID = UUID()
    let openedAt: Date
    /// The date of the note being edited, to show when an edit moves it.
    let originalDay: NightKey?
    var minutes: Int
    var timing = Timing.unknown
    /// The date for a nap with no time. Kept as a civil date, so it stays the same day after travel.
    var day: NightKey
    /// Nil until the user picks a time. The form never supplies one.
    var wake: Date?
    /// The planned rest this answers, if any. It is shown for recall and cleared by saving. Nothing is filled in from it.
    private(set) var rest: Rest?

    init(day: Date? = nil, now: Date = .now, calendar: Calendar = .current) {
        noteID = nil
        originalDay = nil
        minutes = 0
        openedAt = now
        self.day = NightKey(min(day ?? now, now), calendar: calendar)
    }

    init(editing id: UUID, minutes: Int, day: NightKey, now: Date = .now) {
        noteID = id
        originalDay = day
        self.minutes = minutes
        self.day = day
        openedAt = now
    }

    init(after rest: Rest, now: Date = .now, calendar: Calendar = .current) {
        self.init(day: rest.end, now: now, calendar: calendar)
        self.rest = rest
    }

    /// A nap of three hours or more counts as main sleep, which belongs in the full sleep form.
    static var lengths: Range<Int> { 1..<Int(DisplayConventions.napMaximumDuration / 60) }

    /// "Just woke" says something about today only.
    func timings(calendar: Calendar = .current) -> [Timing] {
        day == NightKey(openedAt, calendar: calendar) ? Timing.allCases : [.unknown, .earlier]
    }

    var interval: DateInterval? {
        guard Self.lengths.contains(minutes) else { return nil }
        let end: Date? = switch timing {
        case .unknown: nil
        case .now: openedAt
        case .earlier: wake
        }
        return end.map { DateInterval(start: $0.addingTimeInterval(-TimeInterval(minutes) * 60), end: $0) }
    }

    func problem(now: Date = .now, calendar: Calendar = .current) -> JournalError? {
        guard Self.lengths.contains(minutes) else { return .duration }
        if timing == .unknown {
            guard let date = day.date(in: calendar), date <= now else { return .future }
            return nil
        }
        guard let interval else { return .chooseTime }
        guard interval.end <= now else { return .future }
        let nap = SleepEpisode(fragments: [interval], quality: .manual, origins: [.typed])
        return DayAssigner.isNap(nap, in: calendar) ? nil : .outsideWindow
    }
}

enum JournalError: LocalizedError, Equatable {
    case invalidDose, duration, chooseTime, future, outsideWindow
    /// Recorded sleep that this nap would overlap or join.
    case nearby(DateInterval, SleepSample.Origin)
    /// Health says the user was awake for part of it.
    case awake(DateInterval)
    case openBedtime(Date)
    case unreadable, changed, missing

    var errorDescription: String? {
        switch self {
        case .invalidDose: "Enter a positive whole number in mg or leave the amount blank."
        case .duration: "Choose how long you slept."
        case .chooseTime: "Choose when you woke up."
        case .future: "Choose a time that has already passed."
        case .outsideWindow: "Sleep would count this as part of a night."
        case .nearby(let span, let origin):
            "Sleep from \(Formatting.moment(span.start)) to \(Formatting.moment(span.end)) is already recorded, \(Self.source(origin)). This nap would overlap or join it."
        case .awake(let span): "Health shows you awake from \(Formatting.moment(span.start)) to \(Formatting.moment(span.end))."
        case .openBedtime(let start): "A bedtime you logged at \(Formatting.moment(start)) is still open."
        case .unreadable: "Some sleep records couldn’t be read, so this nap can’t be checked against them. Try again, or save the length only."
        case .changed: "Your data changed while this was saving. Nothing was saved."
        case .missing: "This entry has already been changed or removed."
        }
    }

    private static func source(_ origin: SleepSample.Origin) -> String {
        switch origin {
        case .typed: "entered by you"
        case .automation: "logged by a shortcut"
        case .motionDetected: "detected from phone motion"
        case .healthKit: "from Health"
        }
    }

    /// Problems the full sleep form or the day's own page can settle.
    var needsReview: Bool {
        switch self {
        case .outsideWindow, .nearby, .awake, .openBedtime: true
        default: false
        }
    }
}

extension Notification.Name {
    /// Posted on the main thread when a note or activity is saved, edited or removed.
    static let dayLogChanged = Notification.Name("DayLogChanged")
}

/// Where a saved nap went.
enum NapReceipt: Equatable {
    case note(NightKey)
    case sleep(DateInterval)
}

extension AppEnvironment {
    /// A length becomes a note. A length with a wake time becomes an ordinary sleep entry, after checking that it
    /// stands alone, and replaces the note it came from in the same save.
    ///
    /// Health can still add records later. They follow the usual ranking in SCIENCE.md section 3.
    @discardableResult
    func saveNap(_ draft: NapDraft, now: Date = .now, calendar: Calendar = .current) async throws -> NapReceipt {
        let erasures = eraseCount
        if let problem = draft.problem(now: now, calendar: calendar) { throw problem }
        // An alarm that can't be stopped keeps its rest on screen. The sleep is saved either way.
        if let rest = draft.rest { try? rests.clearAlarm(rest.id) }
        guard let span = draft.interval else {
            try changeJournal { context in
                try rests.consume(draft.rest?.id, now: now)
                if let id = draft.noteID { context.delete(try napNote(id)) }
                else if try !records(draft.newID).isEmpty { return }
                context.insert(JournalRecord(id: draft.newID, nap: draft.day, minutes: draft.minutes))
            }
            return .note(draft.day)
        }
        let zone = TimeZone.current
        let gap = DisplayConventions.fragmentJoinGap
        let range = DateInterval(start: span.start.addingTimeInterval(-gap), end: span.end.addingTimeInterval(gap))
        await settleDetection()
        let read = await combined.readSources(in: range)
        try Task.checkCancellation()
        // Anything can happen during that wait: a deletion, another entry, a flight.
        guard erasures == eraseCount, zone == .current else { throw JournalError.changed }
        guard !read.incomplete else { throw JournalError.unreadable }
        for sample in read.records.samples + (try manual.currentRecords(in: range)).samples {
            if sample.kind == .awake {
                if sample.interval.start < span.end, sample.interval.end > span.start { throw JournalError.awake(sample.interval) }
            } else if sample.interval.start < range.end, sample.interval.end > range.start {
                throw JournalError.nearby(sample.interval, sample.origin)
            }
        }
        if let open = try manual.openEntry(), open.start < range.end { throw JournalError.openBedtime(open.start) }
        try changeJournal { context in
            try rests.consume(draft.rest?.id, now: now)
            if let id = draft.noteID { context.delete(try napNote(id)) }
            try manual.stage(start: span.start, end: span.end, now: now)
        }
        manual.noteHandChange()
        NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
        return .sleep(span)
    }

    /// Activities sit beside the log. They never reach sleep, debt or the forecast. Every save makes a new id, so an
    /// older screen or an Undo can only touch the version it showed.
    @discardableResult
    func logEvent(_ event: DayEventKind, at time: Date = .now, caffeineMG: Int? = nil, replacing id: UUID? = nil,
                  now: Date = .now, calendar: Calendar = .current) throws -> UUID {
        if let caffeineMG, event != .caffeine || caffeineMG <= 0 { throw JournalError.invalidDose }
        guard time <= now else { throw JournalError.future }
        let record = UUID()
        try changeJournal { context in
            if let id {
                guard let old = try records(id).first, case .activity = old.content else { throw JournalError.missing }
                context.delete(old)
            }
            let note = JournalRecord(id: record, event: event, at: time, calendar: calendar)
            note.caffeineMG = caffeineMG
            context.insert(note)
        }
        return record
    }

    func deleteNote(_ id: UUID) throws {
        try changeJournal { context in
            guard let record = try records(id).first else { throw JournalError.missing }
            context.delete(record)
        }
    }

    private func records(_ id: UUID) throws -> [JournalRecord] {
        try container.mainContext.fetch(FetchDescriptor<JournalRecord>(predicate: #Predicate { $0.id == id }))
    }

    private func napNote(_ id: UUID) throws -> JournalRecord {
        guard let record = try records(id).first, case .nap = record.content else { throw JournalError.missing }
        return record
    }

    /// One save for the whole change, with nothing to wait for in between, so it happens fully or not at all.
    private func changeJournal(_ change: (ModelContext) throws -> Void) throws {
        guard !isErasing else { throw JournalError.changed }
        let context = container.mainContext
        if context.hasChanges { try context.save() }
        do {
            try change(context)
            if context.hasChanges { try saveContext(context) }
        } catch {
            context.rollback()
            throw error
        }
        effects.invalidate()
        rests.load()
        NotificationCenter.default.post(name: .dayLogChanged, object: nil)
    }
}

/// Separate preference storage keeps previews and tests independent of the user's choices.
@MainActor @Observable
final class ForecastEffects {
    private let defaults: UserDefaults?
    private static let wakeKey = "omitWakeEstimate"
    private static let coffeeKey = "omitCaffeineEstimate"
    private(set) var revision = 0
    var waking: Bool { didSet { changed(Self.wakeKey, enabled: waking) } }
    var caffeine: Bool { didSet { changed(Self.coffeeKey, enabled: caffeine) } }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        waking = defaults?.bool(forKey: Self.wakeKey) != true
        caffeine = defaults?.bool(forKey: Self.coffeeKey) != true
    }

    func invalidate() { revision += 1 }

    private func changed(_ key: String, enabled: Bool) {
        if enabled { defaults?.removeObject(forKey: key) }
        else { defaults?.set(true, forKey: key) }
        invalidate()
        NotificationCenter.default.post(name: .dayLogChanged, object: nil)
    }

    func reset() {
        waking = true
        caffeine = true
    }
}

extension AppEnvironment {
    func forecastEffects(through end: Date) -> (values: ShortTermEstimates, unavailable: Bool) {
        let fallback = ShortTermEstimates(waking: effects.waking, caffeine: false)
        guard effects.caffeine else { return (fallback, false) }
        // A full waking day may extend past midnight. Each sample still uses only its own preceding day.
        let start = end.addingTimeInterval(-2 * ShortTermEstimates.horizon)
        let kind = DayEventKind.caffeine.rawValue
        do {
            let rows = try container.mainContext.fetch(FetchDescriptor<JournalRecord>(
                predicate: #Predicate { row in
                    row.eventRaw == kind && (row.time ?? start) >= start && (row.time ?? end) <= end
                }, sortBy: [SortDescriptor(\.time)]))
            var doses: [CaffeineIntake] = []
            var unknown = 0
            for row in rows {
                guard case .activity(.caffeine, let time) = row.content, time >= start, time <= end else { continue }
                guard let amount = row.caffeineMG else { unknown += 1; continue }
                doses.append(CaffeineIntake(time: time, milligrams: Double(amount)))
            }
            return (ShortTermEstimates(waking: effects.waking, doses: doses, unknown: unknown), false)
        } catch { return (fallback, true) }
    }
}
