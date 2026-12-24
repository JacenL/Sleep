import Foundation
import Observation
import SleepScience
import SwiftData

/// The latest planned rest. It says when a rest was meant to end and what would mark it, never whether anyone slept.
/// At most one is stored.
@Model
final class RestSession {
    /// Also the id of its alarm, so the two can always be matched up again.
    var id: UUID
    var startedAt: Date
    var plannedEnd: Date
    /// Set only when the user ended it early.
    var endedAt: Date?
    var alertRaw: String
    var alarmRaw: String?

    init(_ rest: Rest) {
        id = rest.id
        startedAt = rest.start
        plannedEnd = rest.plannedEnd
        endedAt = rest.endedAt
        alertRaw = rest.alert.rawValue
        alarmRaw = rest.alarm?.rawValue
    }

    var value: Rest {
        // An alarm state this version doesn't know may still have an alarm behind it.
        Rest(id: id, start: startedAt, plannedEnd: plannedEnd, endedAt: endedAt, alert: Rest.Alert(rawValue: alertRaw) ?? .none,
             alarm: alarmRaw.map { Rest.AlarmState(rawValue: $0) ?? .clearing })
    }
}

struct Rest: Equatable, Sendable {
    enum Alert: String, Sendable {
        case none
        /// A timer the user's own shortcut starts. This app can't see or stop it.
        case clock
        case alarm
    }

    enum AlarmState: String, Sendable {
        /// Saved before iOS is asked, so an interrupted start can be found again.
        case scheduling
        case scheduled
        /// Asked to stop, and not yet seen to be gone.
        case clearing
        /// Not in iOS's list of alarms.
        case gone
    }

    let id: UUID
    let start: Date
    let plannedEnd: Date
    var endedAt: Date?
    let alert: Alert
    var alarm: AlarmState?

    var end: Date { endedAt ?? plannedEnd }
    var mayHaveAlarm: Bool { alarm != nil && alarm != .gone }
    func isRunning(at now: Date) -> Bool { endedAt == nil && now < plannedEnd }
}

/// How the user said how long they have.
enum RestPlan: Equatable, Sendable {
    case minutes(Int)
    case until(Date)

    /// The same range of lengths as a quick nap.
    func window(from now: Date) throws -> DateInterval {
        switch self {
        case .minutes(let minutes):
            guard NapDraft.lengths.contains(minutes) else { throw RestError.length }
            return DateInterval(start: now, duration: Double(minutes) * 60)
        case .until(let end):
            guard end > now, end.timeIntervalSince(now) < DisplayConventions.napMaximumDuration else { throw RestError.length }
            return DateInterval(start: now, end: end)
        }
    }
}

enum RestError: LocalizedError, Equatable {
    case length, busy, changed, stillRunning
    case openBedtime(Date)
    case alarmsOff, alarmsUndecided, alarmLimit, alarmFailed, alarmMayStillSound, alarmOutlivedErase

    var errorDescription: String? {
        switch self {
        case .length: "Choose an end within the next 3 hours."
        case .busy: "Another rest is still starting."
        case .changed: "Your data changed while this was starting. Nothing was started."
        case .stillRunning: "This rest is still running."
        case .openBedtime(let start): "A bedtime you logged at \(Formatting.moment(start)) is still open. End it in Nights first."
        case .alarmsOff: "Alarms are off for Sleep in Settings, so no rest was started. Turn them on, or rest without an alarm."
        case .alarmsUndecided: "Start one nap with a wake alarm in the app first, so iOS can ask you about alarms."
        case .alarmLimit: "iOS has no room for another alarm from Sleep, so no rest was started. Try again, or rest without an alarm."
        case .alarmFailed: "The alarm couldn’t be set, so no rest was started. Try again, or rest without an alarm."
        case .alarmMayStillSound: "The alarm may still sound. Try again, or stop it when it rings."
        case .alarmOutlivedErase: "Everything was deleted except one rest, because its alarm may still sound. Delete again to remove it."
        }
    }
}

/// Runs the one planned rest, and its alarm if it has one. Nothing here writes sleep.
///
/// Every step is saved before iOS is asked to act on it, and only iOS's own list decides whether an alarm exists. An
/// interruption at any point therefore leaves something `reconcile` can settle.
@MainActor @Observable
final class RestKeeper {
    enum Start: Equatable {
        case started(Rest)
        /// One was already running. Nothing changed.
        case already(Rest)
    }

    private(set) var current: Rest?
    /// iOS's list of alarms couldn't be read, so nothing can be said about this one.
    private(set) var isUnsure = false
    private(set) var isStarting = false
    @ObservationIgnored private unowned let environment: AppEnvironment
    @ObservationIgnored private let alarms: any AlarmSource
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []
    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// An unanswered rest leaves the screen after this long. It never counted as sleep, so nothing is lost.
    static let receiptLife: TimeInterval = 12 * 3600

    init(environment: AppEnvironment, alarms: any AlarmSource) {
        self.environment = environment
        self.alarms = alarms
        load()
    }

    isolated deinit { watcher?.cancel() }

    var alarmAccess: AlarmAccess { alarms.access }
    private var context: ModelContext { environment.container.mainContext }

    func load() { current = (try? context.fetch(FetchDescriptor<RestSession>()))?.first?.value }

    /// `now` is asked again after the permission prompt, which can stay up for any length of time.
    func start(_ plan: RestPlan, alert: Rest.Alert, now: () -> Date = { .now }) async throws -> Start {
        guard !environment.isErasing else { throw RestError.changed }
        guard !isStarting else { throw RestError.busy }
        reconcile(now: now())
        if let current, current.isRunning(at: now()) { return .already(current) }
        isStarting = true
        defer {
            isStarting = false
            for one in waiting { one.resume() }
            waiting = []
        }
        let erasures = environment.eraseCount
        _ = try plan.window(from: now())
        try checkBedtime()
        if alert == .alarm {
            guard try await alarms.authorize() else { throw RestError.alarmsOff }
            guard erasures == environment.eraseCount else { throw RestError.changed }
            try checkBedtime()
        }
        let window = try plan.window(from: now())
        if let old = current { try clearAlarm(old.id) }
        let previous = current
        let rest = Rest(id: UUID(), start: window.start, plannedEnd: window.end, alert: alert, alarm: alert == .alarm ? .scheduling : nil)
        try store(rest)
        guard alert == .alarm else { return .started(rest) }
        watch()
        do {
            try await alarms.schedule(rest.id, at: window.end)
        } catch {
            // It may have been set before the error, so ask before giving up on it.
            guard let present = try? alarms.list() else {
                isUnsure = true
                throw RestError.alarmMayStillSound
            }
            guard present.contains(rest.id) else {
                try store(previous)
                throw error as? RestError ?? .alarmFailed
            }
        }
        isUnsure = false
        // The alarm exists whether or not this save works. If it doesn't, the next check finds the alarm by its id.
        update(rest.id) { $0.alarm = .scheduled }
        return .started(current ?? rest)
    }

    /// Ends a rest early, or stops the alarm of one that is over. A late request for an older rest does nothing.
    func end(_ id: UUID, now: Date = .now) throws {
        guard let rest = current, rest.id == id else { return }
        guard !isStarting else { throw RestError.busy }
        if rest.isRunning(at: now) || rest.mayHaveAlarm {
            var ended = rest
            // The clock may have been set back since the start.
            if rest.isRunning(at: now) { ended.endedAt = max(now, rest.start) }
            if rest.mayHaveAlarm { ended.alarm = .clearing }
            try store(ended)
        }
        try clearAlarm(id)
    }

    /// Closes the finished rest without saying anything about sleep.
    func dismiss(_ id: UUID, now: Date = .now) throws {
        guard let rest = current, rest.id == id else { return }
        guard !rest.isRunning(at: now) else { throw RestError.stillRunning }
        try clearAlarm(id)
        try store(nil)
    }

    /// Removes the rest a nap was logged for, as part of that save. One still running, or with an alarm that may
    /// sound, stays.
    func consume(_ id: UUID?, now: Date) throws {
        guard let id, let rest = current, rest.id == id, !rest.isRunning(at: now), !rest.mayHaveAlarm else { return }
        for row in try context.fetch(FetchDescriptor<RestSession>()) where row.id == id { context.delete(row) }
    }

    /// Compares what is stored with iOS's list. Safe to call often.
    func reconcile(now: Date = .now) {
        guard !isStarting, !environment.isErasing else { return }
        load()
        if current?.mayHaveAlarm == true || alarms.access != .undecided {
            watch()
            if let present = try? alarms.list() {
                isUnsure = false
                // An alarm with no rest has no other way to be found or stopped.
                for stray in present where stray != current?.id { alarms.remove(stray) }
                if let rest = current, rest.alert == .alarm { settle(rest, isPresent: present.contains(rest.id)) }
            } else {
                isUnsure = current?.mayHaveAlarm == true
            }
        }
        if let rest = current, !rest.isRunning(at: now), !rest.mayHaveAlarm, now.timeIntervalSince(rest.end) > Self.receiptLife {
            try? store(nil)
        }
    }

    private func settle(_ rest: Rest, isPresent: Bool) {
        switch (rest.alarm, isPresent) {
        case (.clearing, _): try? clearAlarm(rest.id)
        case (.scheduled, true), (.gone, false), (nil, false): break
        case (_, true) where rest.endedAt != nil: try? clearAlarm(rest.id)
        case (_, true): update(rest.id) { $0.alarm = .scheduled }
        case (_, false): update(rest.id) { $0.alarm = .gone }
        }
    }

    /// Returns only once iOS no longer lists the alarm.
    func clearAlarm(_ id: UUID) throws {
        guard let rest = current, rest.id == id, rest.mayHaveAlarm else { return }
        alarms.remove(id)
        guard let present = try? alarms.list() else {
            isUnsure = true
            throw RestError.alarmMayStillSound
        }
        isUnsure = false
        guard !present.contains(id) else { throw RestError.alarmMayStillSound }
        update(id) { $0.alarm = .gone }
    }

    /// Waits for a start that is already under way.
    func settle() async {
        guard isStarting else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Before everything is deleted. False if the alarm may still be set.
    func clearForErase() -> Bool {
        load()
        guard let rest = current else { return true }
        return (try? clearAlarm(rest.id)) != nil
    }

    private func checkBedtime() throws {
        if let open = try environment.manual.openEntry() { throw RestError.openBedtime(open.start) }
    }

    /// The only row, or none, in one save.
    private func store(_ rest: Rest?) throws {
        if context.hasChanges { try context.save() }
        do {
            for row in try context.fetch(FetchDescriptor<RestSession>()) { context.delete(row) }
            if let rest { context.insert(RestSession(rest)) }
            if context.hasChanges { try environment.saveContext(context) }
        } catch {
            context.rollback()
            load()
            throw error
        }
        current = rest
    }

    /// Records what iOS has already done, so what is shown stays true even if the save fails.
    private func update(_ id: UUID, _ change: (inout Rest) -> Void) {
        guard var rest = current, rest.id == id else { return }
        change(&rest)
        try? store(rest)
        current = rest
    }

    /// Follows iOS's alarms while the app is running, once there is a reason to.
    private func watch() {
        guard watcher == nil else { return }
        let changes = alarms.changes()
        watcher = Task { [weak self] in
            for await _ in changes { self?.reconcile() }
        }
    }
}
