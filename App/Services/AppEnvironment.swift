import Foundation
import SwiftData
import SleepScience

/// The app's services, built once. Views get them through view models, never directly.
@MainActor
final class AppEnvironment {
    static let shared: AppEnvironment = {
        #if DEBUG
        // `-fixture <name>` runs the app on an invented history, in memory, for checking screens in the simulator.
        if let name = UserDefaults.standard.string(forKey: "fixture"),
           let history = FixtureSleepStore.History(rawValue: name) {
            #if targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "reminderDeliveryTest") {
                return AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(),
                                      extraStores: [FixtureSleepStore(history)],
                                      reminders: NotificationScheduler(center: DeviceReminderCenter()))
            }
            #endif
            if let decision = UserDefaults.standard.string(forKey: "motionChoice") {
                let motion = FakeMotionHistoryProvider.sampleWeek(endingAt: .now, calendar: .current)
                motion.authorization = .notDetermined
                motion.firstDecision = decision == "grant" ? .authorized : .denied
                return .preview(history, motion: motion)
            }
            if UserDefaults.standard.bool(forKey: "sampleCheckIns") { return .previewWithCheckIns() }
            return .preview(history)
        }
        // A week that must have all seven decisions cannot end at the
        // wall clock. At 2 am the fixture's final sleeper is still in bed.
        if UserDefaults.standard.bool(forKey: "completedMotionWeek") {
            let calendar = Calendar.current
            let end = calendar.date(bySettingHour: 16, minute: 0, second: 0, of: .now)!
            let environment = AppEnvironment(container: Persistence.inMemory(), healthKit: nil,
                motion: FakeMotionHistoryProvider.sampleWeek(endingAt: end, calendar: calendar))
            environment.fixtureDetectionTime = end
            return environment
        }
        // The app opened two minutes after waking, before movement has confirmed it. Pair with -previewHour 6.9.
        if UserDefaults.standard.bool(forKey: "justWoke") {
            let calendar = Calendar.current
            let opened = calendar.date(bySettingHour: 6, minute: 52, second: 0, of: .now)!
            let environment = AppEnvironment(container: Persistence.inMemory(), healthKit: nil,
                motion: FakeMotionHistoryProvider.sampleWeek(endingAt: opened, calendar: calendar))
            environment.fixtureDetectionTime = opened
            environment.openSince = opened
            return environment
        }
        // Other simulator scenarios exercise detection up to the actual time.
        if UserDefaults.standard.bool(forKey: "fakeMotion") {
            return AppEnvironment(container: Persistence.inMemory(), healthKit: nil,
                                  motion: FakeMotionHistoryProvider.sampleWeek(endingAt: .now, calendar: .current))
        }
        #endif
        let environment = AppEnvironment(container: Persistence.shared, healthKit: HealthKitSleepStore(),
                                         motion: CoreMotionHistoryProvider(),
                                         reminders: NotificationScheduler(center: DeviceReminderCenter(), defaults: .standard),
                                         workouts: WorkoutLog(source: HealthWorkouts(), defaults: .standard),
                                         alarms: SystemAlarms(), forecastDefaults: .standard)
        environment.recordsUse = true
        return environment
    }()

    let container: ModelContainer
    let manual: ManualSleepStore
    let healthKit: HealthKitSleepStore?
    let motion: any MotionHistoryProvider
    let combined: CombinedSleepStore
    let workouts: WorkoutLog
    private let alarms: any AlarmSource
    private(set) lazy var rests = RestKeeper(environment: self, alarms: alarms)
    let effects: ForecastEffects
    let reminders: NotificationScheduler
    /// Off for invented histories, whose nights must not depend on when a test happens to run.
    var recordsUse = false
    /// When the app last came to the front, while it is there. In the morning that says the owner is up.
    private(set) var openSince: Date?
    /// Counts deletions of everything. A save that was waiting when one began must not write afterwards.
    var eraseCount = 0
    var isErasing = false
    /// Replaced in tests, to make a journal save fail.
    var saveContext: (ModelContext) throws -> Void = { try $0.save() }
    private var detectionInProgress: Task<Void, Error>?
    #if DEBUG
    private var fixtureDetectionTime: Date?
    #endif

    init(container: ModelContainer, healthKit: HealthKitSleepStore?, motion: any MotionHistoryProvider,
         extraStores: [any SleepStore] = [], reminders: NotificationScheduler = NotificationScheduler(),
         workouts: WorkoutLog = WorkoutLog(source: MemoryWorkouts()), alarms: any AlarmSource = MemoryAlarms(),
         forecastDefaults: UserDefaults? = nil) {
        effects = ForecastEffects(defaults: forecastDefaults)
        self.workouts = workouts
        self.alarms = alarms
        self.reminders = reminders
        self.container = container
        manual = ManualSleepStore(container: container)
        self.healthKit = healthKit
        self.motion = motion
        combined = CombinedSleepStore([manual] + (healthKit.map { [$0] } ?? []) + extraStores)
    }

    func settings() -> AppSettings {
        let context = container.mainContext
        if let existing = try? context.fetch(FetchDescriptor<AppSettings>()).first { return existing }
        let created = AppSettings()
        context.insert(created)
        try? context.save()
        return created
    }

    /// Called as the app comes to the front and goes to the background. Both mean someone is up, unless iOS started
    /// the app in the background by itself, for a refresh or a Health update.
    func noteUse(inFront: Bool, at time: Date = .now) {
        guard recordsUse, inFront || openSince != nil else { return }
        openSince = inFront ? time : nil
        try? manual.logAppUse(at: time)
    }

    /// Discards stale bedtimes and resolves every recent night from motion history. Safe to call often.
    func runDetection(now: Date = .now, calendar: Calendar = .current) async throws {
        #if DEBUG
        let now = fixtureDetectionTime ?? now
        #endif
        try manual.discardStaleOpenEntries(now: now)
        guard motion.mayRead else { return }
        // Dismissing a permission sheet can resume the app while setup is
        // already backfilling. Both callers should await the same sensor pass.
        if let detectionInProgress { return try await detectionInProgress.value }
        let task = Task { @MainActor in
            // After a rule change, decide the nights still in the phone's history once more.
            let newRule = settings().detectionRule < NightDetector.ruleVersion
            let outcome = try await NightDetectionService(provider: motion, manualStore: manual, combined: combined)
                .run(now: now, calendar: calendar, redecide: newRule, openSince: openSince)
            if outcome.completed { settings().lastDetectionRun = now }
            if outcome.appliedRule { settings().detectionRule = NightDetector.ruleVersion }
            try container.mainContext.save()
        }
        detectionInProgress = task
        defer { detectionInProgress = nil }
        try await task.value
    }

    /// Waits for a sensor pass that is already under way, whether or not it succeeds.
    func settleDetection() async { _ = try? await detectionInProgress?.value }

    /// Also works without an active scene, such as a Shortcuts action or a Health update.
    func refreshReminders() async {
        guard reminders.enabled else { return }
        if (try? manual.openEntry()) != nil {
            await reminders.refresh(nil, paused: true, calendar: .current)
            return
        }
        await Dashboard(environment: self).refresh()
    }

    /// Environment for previews and tests: in-memory storage, no HealthKit, scripted motion.
    static func preview(_ history: FixtureSleepStore.History = .regular,
                        motion: FakeMotionHistoryProvider = FakeMotionHistoryProvider()) -> AppEnvironment {
        AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion,
                       extraStores: [FixtureSleepStore(history)])
    }
}
