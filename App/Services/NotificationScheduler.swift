import Foundation
import Observation
import SleepScience
@preconcurrency import UserNotifications

enum ReminderAccess { case unknown, allowed, denied }

@MainActor
protocol ReminderCenter: AnyObject {
    func access() async -> ReminderAccess
    func requestAccess() async throws
    func pendingIDs() async -> Set<String>
    func remove(_ ids: [String])
    func schedule(_ reminder: SleepReminder, id: String) async throws
}

extension EnergyEvent.Kind {
    var reminderName: String {
        switch self {
        case .dailyPeak: "Daily peak"
        case .morningPeak: "Morning peak"
        case .afternoonDip: "Afternoon dip"
        case .eveningPeak: "Evening peak"
        case .lowEnergy: "Lower energy"
        case .windDown: "Wind down"
        }
    }

    var reminderBody: String {
        switch self {
        case .dailyPeak: "You’re likely near your highest alertness of the day."
        case .morningPeak: "Your predicted morning rise in alertness is near its peak."
        case .afternoonDip: "Your alertness may dip around now."
        case .eveningPeak: "Your predicted evening rise in alertness is near its peak."
        case .lowEnergy: "You may start to feel sleepier around now."
        case .windDown: "Your bedtime is about 90 minutes away."
        }
    }
}

/// Local, non-repeating requests. Absolute UTC components disambiguate the repeated
/// hour when clocks move back. Refresh recomputes local times after travel.
@MainActor
final class DeviceReminderCenter: NSObject, ReminderCenter, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func access() async -> ReminderAccess {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .notDetermined: return .unknown
        default: return .denied
        }
    }

    func requestAccess() async throws {
        _ = try await center.requestAuthorization(options: [.alert, .sound])
    }

    func pendingIDs() async -> Set<String> {
        Set(await center.pendingNotificationRequests().map(\.identifier))
    }

    func remove(_ ids: [String]) { center.removePendingNotificationRequests(withIdentifiers: ids) }

    static func trigger(for date: Date) -> UNCalendarNotificationTrigger {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let exact = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.up))
        let parts = calendar.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: exact)
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    }

    func schedule(_ reminder: SleepReminder, id: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = reminder.kind == .windDown ? "Wind down" : "Predicted " + reminder.kind.reminderName.lowercased()
        content.body = reminder.kind.reminderBody
        content.sound = .default
        #if DEBUG && targetEnvironment(simulator)
        if id == Self.probeID {
            content.title = "Sleep reminder test"
            content.body = "Simulator delivery check"
            content.sound = nil
        }
        #endif
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: Self.trigger(for: reminder.date)))
    }

    #if DEBUG && targetEnvironment(simulator)
    static let probeID = "sleep.simulator.delivery-test"
    var probeDelivered: (() -> Void)?
    #endif

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        #if DEBUG && targetEnvironment(simulator)
        let id = notification.request.identifier
        await MainActor.run { if id == Self.probeID { probeDelivered?() } }
        #endif
        return [.banner, .sound]
    }
}

/// Previews and tests never call the system unless the simulator delivery test explicitly opts in.
@MainActor
final class MemoryReminderCenter: ReminderCenter {
    var authorization: ReminderAccess = .unknown
    var decision: ReminderAccess = .allowed
    var pending = [String: SleepReminder]()
    var requests = 0
    var additions = 0
    var addFailure: Error?

    func access() async -> ReminderAccess { authorization }
    func requestAccess() async throws { requests += 1; authorization = decision }
    func pendingIDs() async -> Set<String> { Set(pending.keys) }
    func remove(_ ids: [String]) { for id in ids { pending[id] = nil } }
    func schedule(_ reminder: SleepReminder, id: String) async throws {
        if let addFailure { throw addFailure }
        additions += 1
        pending[id] = reminder
    }
}

@MainActor @Observable
final class NotificationScheduler {
    private let center: any ReminderCenter
    private let defaults: UserDefaults?
    private static let key = "localReminderPreferences"
    static let prefix = "sleep.event."
    private(set) var preferences: ReminderPreferences
    private(set) var access: ReminderAccess = .unknown
    private(set) var upcoming: [SleepReminder] = []
    private(set) var error: String?
    private(set) var paused = false
    private var checked = false
    private var revision = 0
    private var worker: Task<Void, Never>?
    private var next: Work?
    private struct Work {
        let data: Dashboard.Snapshot?
        let paused: Bool
        let calendar: Calendar
    }
    var backgroundUnavailable = false
    var usesSystemCenter: Bool { defaults != nil }
    var enabled: Bool { !preferences.enabled.isEmpty }

    init(center: any ReminderCenter = MemoryReminderCenter(), defaults: UserDefaults? = nil) {
        self.center = center
        self.defaults = defaults
        preferences = defaults?.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(ReminderPreferences.self, from: $0)
        } ?? ReminderPreferences()
    }

    /// Only an explicit save may show the system prompt.
    func save(_ draft: ReminderPreferences) async throws {
        access = await center.access()
        if !draft.enabled.isEmpty && access == .unknown {
            try await center.requestAccess()
            access = await center.access()
        }
        let data = try JSONEncoder().encode(draft)
        defaults?.set(data, forKey: Self.key)
        preferences = draft
        checked = false
        // Disable immediately, even if the sleep store is slow or unavailable.
        if !enabled || access != .allowed {
            await refresh(nil, paused: false, calendar: .current)
        }
    }

    func checkAccess() async { access = await center.access() }

    /// Different dashboards can load Health data concurrently. Order the reads by
    /// their start, so a late response can't replace a newer plan or a pause.
    func beginRead() -> Int {
        revision += 1
        return revision
    }

    /// Serialize writes from foreground, Health updates and the settings editor.
    /// An update arriving during a write queues only the latest snapshot.
    func refresh(_ data: Dashboard.Snapshot?, paused: Bool, calendar: Calendar, read: Int? = nil) async {
        if let read {
            guard read == revision else { return }
        } else {
            revision += 1
        }
        if !enabled && checked && worker == nil { return }
        next = Work(data: data, paused: paused, calendar: calendar)
        if let worker { await worker.value; return }
        let task = Task { @MainActor in
            while let work = self.next {
                self.next = nil
                await self.apply(work)
            }
            self.worker = nil
        }
        worker = task
        await task.value
    }

    private func apply(_ work: Work) async {
        access = await center.access()
        let desired = preferences
        var events: [SleepReminder] = []
        if let data = work.data, !work.paused, !desired.enabled.isEmpty, access == .allowed {
            events = await Task.detached(priority: .utility) {
                SleepReminder.upcoming(days: data.days, plan: data.plan, preferences: data.preferences,
                                       reminders: desired, circadianType: data.circadianType, now: data.createdAt,
                                       calendar: work.calendar, estimates: .live,
                                       fallAsleepAllowance: data.allowance)
            }.value
        }
        let existing = await center.pendingIDs().filter { $0.hasPrefix(Self.prefix) }
        guard next == nil, desired == preferences else { return }
        let ids = Set(events.map(Self.identifier))
        let stale = existing.subtracting(ids)
        if !stale.isEmpty { center.remove(Array(stale)) }
        var accepted: [SleepReminder] = []
        var failure: String?
        for event in events {
            guard next == nil, desired == preferences else { return }
            let id = Self.identifier(event)
            do {
                if !existing.contains(id) { try await center.schedule(event, id: id) }
                accepted.append(event)
            } catch { failure = error.localizedDescription }
        }
        guard next == nil, desired == preferences else { return }
        upcoming = accepted
        error = failure
        paused = work.paused
        checked = desired == preferences
    }

    private static func identifier(_ event: SleepReminder) -> String {
        prefix + event.kind.rawValue + "." + String(event.date.timeIntervalSince1970.rounded(.up))
    }

    #if DEBUG && targetEnvironment(simulator)
    private(set) var probeReceived = false
    func testDelivery() async throws {
        guard let device = center as? DeviceReminderCenter else { return }
        if await device.access() == .unknown { try await device.requestAccess() }
        access = await device.access()
        guard access == .allowed else { return }
        device.probeDelivered = { [weak self] in self?.probeReceived = true }
        try await device.schedule(SleepReminder(kind: .windDown, date: .now.addingTimeInterval(4)),
                                  id: DeviceReminderCenter.probeID)
    }
    #endif
}
