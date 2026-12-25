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
    func scheduleCheckIn(at date: Date, id: String) async throws
}

/// What a check-in prompt says. It asks; it never reports a score, and missing one costs nothing.
enum CheckInNotification {
    static let title = "How alert do you feel?"
    static let body = "Tap to rate it. Takes a few seconds, and missing one is fine."
    /// Marks the notification as one that should open the rating form.
    static let category = "sleep.checkin"
    /// Tapping the notification itself, rather than swiping it away.
    static let openAction = UNNotificationDefaultActionIdentifier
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

    private(set) var warning: String?
    nonisolated static let checkProbe = "sleep.test.check-in"
    var checkDelivered: (() -> Void)?

    func access() async -> ReminderAccess {
        let settings = await center.notificationSettings()
        warning = nil
        if settings.authorizationStatus == .provisional {
            warning = "iOS delivers these notifications quietly."
        } else if settings.alertSetting == .disabled || settings.alertStyle == .none {
            warning = "Notification banners are off in iOS."
        } else if settings.lockScreenSetting == .disabled {
            warning = "Notifications are hidden on the Lock Screen."
        } else if settings.scheduledDeliverySetting == .enabled {
            warning = "Scheduled Summary can delay reminders."
        } else if settings.soundSetting == .disabled {
            warning = "Notification sounds are off in iOS."
        }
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

    func scheduleCheckIn(at date: Date, id: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = CheckInNotification.title
        content.body = CheckInNotification.body
        content.categoryIdentifier = CheckInNotification.category
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: Self.trigger(for: date)))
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

    /// Tapping a check-in prompt opens the rating form, which is the whole point of sending it.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           didReceive response: UNNotificationResponse) async {
        let category = response.notification.request.content.categoryIdentifier
        let action = response.actionIdentifier
        _ = await MainActor.run { CheckInRoute.shared.handle(category: category, action: action) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let id = notification.request.identifier
        if id == Self.checkProbe { await MainActor.run { checkDelivered?() } }
        #if DEBUG && targetEnvironment(simulator)
        await MainActor.run { if id == Self.probeID { probeDelivered?() } }
        #endif
        return [.banner, .list, .sound]
    }
}

/// Previews and tests never call the system unless the simulator delivery test explicitly opts in.
@MainActor
final class MemoryReminderCenter: ReminderCenter {
    var authorization: ReminderAccess = .unknown
    var decision: ReminderAccess = .allowed
    var pending = [String: SleepReminder]()
    var pendingCheckIns = [String: Date]()
    var requests = 0
    var additions = 0
    var discardNewRequests = false
    var addFailure: Error?

    func access() async -> ReminderAccess { authorization }
    func requestAccess() async throws { requests += 1; authorization = decision }
    func pendingIDs() async -> Set<String> { Set(pending.keys).union(pendingCheckIns.keys) }
    func remove(_ ids: [String]) { for id in ids { pending[id] = nil; pendingCheckIns[id] = nil } }
    func schedule(_ reminder: SleepReminder, id: String) async throws {
        if let addFailure { throw addFailure }
        additions += 1
        if !discardNewRequests { pending[id] = reminder }
    }

    func scheduleCheckIn(at date: Date, id: String) async throws {
        if let addFailure { throw addFailure }
        additions += 1
        if !discardNewRequests { pendingCheckIns[id] = date }
    }
}

@MainActor @Observable
final class NotificationScheduler {
    private let center: any ReminderCenter
    private let defaults: UserDefaults?
    private static let key = "localReminderPreferences"
    static let prefix = "sleep.event."
    static let checkInPrefix = "sleep.checkin."
    private(set) var preferences: ReminderPreferences
    private(set) var deliveryWarning: String?
    private(set) var checkTestStatus: String?
    private(set) var access: ReminderAccess = .unknown {
        didSet { deliveryWarning = access == .allowed ? (center as? DeviceReminderCenter)?.warning : nil }
    }
    private(set) var upcoming: [SleepReminder] = []
    private(set) var upcomingCheckIns: [Date] = []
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
    var enabled: Bool { preferences.wantsNotifications }

    /// Set once, the first time this version runs: the owner asked for check-ins to be set up
    /// rather than offered. It only writes the preference, so no system prompt appears here, and
    /// Settings can switch them off again.
    private static let checkInsOfferedKey = "checkInsConfigured"

    init(center: any ReminderCenter = MemoryReminderCenter(), defaults: UserDefaults? = nil) {
        self.center = center
        self.defaults = defaults
        var stored = defaults?.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(ReminderPreferences.self, from: $0)
        } ?? ReminderPreferences()
        if let defaults, !defaults.bool(forKey: Self.checkInsOfferedKey) {
            defaults.set(true, forKey: Self.checkInsOfferedKey)
            if stored.checkInsPerDay == 0 {
                stored.checkInsPerDay = DisplayConventions.defaultCheckInsPerDay
                if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: Self.key) }
            }
        }
        // One-time owner choice on this upgrade. Later edits, including “off”, always win.
        if let defaults, !defaults.bool(forKey: "energyRemindersConfigured") {
            if stored.checkInsPerDay > 0 {
                stored.enabled = Set(EnergyEvent.Kind.allCases)
                if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: Self.key) }
            }
            defaults.set(true, forKey: "energyRemindersConfigured")
        }
        preferences = stored
    }

    /// Only an explicit save may show the system prompt.
    func save(_ draft: ReminderPreferences) async throws {
        access = await center.access()
        if draft.wantsNotifications && access == .unknown {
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

    /// A user-initiated check uses the same category, trigger and tap route as real prompts.
    func testCheckIn() async throws {
        guard let device = center as? DeviceReminderCenter else { return }
        await checkAccess()
        guard access == .allowed else { return }
        checkTestStatus = nil
        device.checkDelivered = { [weak self] in self?.checkTestStatus = "Check-in received" }
        try await device.scheduleCheckIn(at: .now.addingTimeInterval(6), id: DeviceReminderCenter.checkProbe)
        if checkTestStatus == nil { checkTestStatus = "Test scheduled. Expect a check-in in about six seconds." }
    }

    func checkAccess() async { access = await center.access() }

    /// Ask iOS for permission, on an explicit tap. Settings written for someone — the check-ins
    /// the owner asked to have set up — never went through `save`, so nothing had asked yet, and
    /// a switch that is on while iOS was never asked sends nothing at all.
    func allowNotifications() async throws {
        access = await center.access()
        guard access == .unknown else { return }
        try await center.requestAccess()
        access = await center.access()
        checked = false
    }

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
                                       fallAsleepAllowance: data.allowance, shortTerm: data.shortTerm)
            }.value
        }
        var prompts: [Date] = []
        if let data = work.data, !work.paused, desired.checkInsPerDay > 0, access == .allowed {
            prompts = await Task.detached(priority: .utility) {
                CheckInPlan.upcoming(days: data.days, plan: data.plan, preferences: data.preferences,
                                     perDay: desired.checkInsPerDay, quietHours: desired.quietHours,
                                     circadianType: data.circadianType, now: data.createdAt,
                                     calendar: work.calendar, estimates: .live,
                                     fallAsleepAllowance: data.allowance)
            }.value
        }
        let pending = await center.pendingIDs()
        let existing = pending.filter { $0.hasPrefix(Self.prefix) }
        let existingPrompts = pending.filter { $0.hasPrefix(Self.checkInPrefix) }
        guard next == nil, desired == preferences else { return }
        let ids = Set(events.map(Self.identifier))
        let stale = existing.subtracting(ids)
        if !stale.isEmpty { center.remove(Array(stale)) }
        let promptIDs = Set(prompts.map(Self.checkInIdentifier))
        let stalePrompts = existingPrompts.subtracting(promptIDs)
        if !stalePrompts.isEmpty { center.remove(Array(stalePrompts)) }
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
        var acceptedPrompts: [Date] = []
        for prompt in prompts {
            guard next == nil, desired == preferences else { return }
            let id = Self.checkInIdentifier(prompt)
            do {
                if !existingPrompts.contains(id) { try await center.scheduleCheckIn(at: prompt, id: id) }
                acceptedPrompts.append(prompt)
            } catch { failure = error.localizedDescription }
        }
        guard next == nil, desired == preferences else { return }
        // Submission can succeed while a request is absent from the device queue.
        // Confirm both types with iOS before advertising the schedule.
        let retained = await center.pendingIDs()
        guard next == nil, desired == preferences else { return }
        upcoming = accepted.filter { retained.contains(Self.identifier($0)) }
        upcomingCheckIns = acceptedPrompts.filter { retained.contains(Self.checkInIdentifier($0)) }
        if failure == nil && (upcoming.count != accepted.count || upcomingCheckIns.count != acceptedPrompts.count) {
            failure = "iOS didn’t keep all the reminders. Refresh the schedule."
        }
        // Device-local diagnostic only. Never store forecast times, scores or notification content.
        if desired.wantsNotifications {
            defaults?.set(["allowed": access == .allowed, "paused": work.paused,
                           "checkIns": upcomingCheckIns.count, "events": upcoming.count,
                           "warning": deliveryWarning ?? "", "error": failure != nil] as [String: Any],
                          forKey: "reminderQueueStatus")
        } else {
            defaults?.removeObject(forKey: "reminderQueueStatus")
        }
        error = failure
        paused = work.paused
        checked = desired == preferences
    }

    private static func identifier(_ event: SleepReminder) -> String {
        prefix + event.kind.rawValue + "." + String(event.date.timeIntervalSince1970.rounded(.up))
    }

    private static func checkInIdentifier(_ date: Date) -> String {
        checkInPrefix + String(date.timeIntervalSince1970.rounded(.up))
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
