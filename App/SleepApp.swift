import BackgroundTasks
import SwiftData
import SwiftUI

@main
struct SleepApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Typography.dressBars()
        // HealthKit background delivery only reaches the app if the observer is registered at every launch.
        let env = AppEnvironment.shared
        env.healthKit?.onChange = { [weak env] in
            await env?.refreshReminders()
            NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
        }
        env.healthKit?.startObserving()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(AppEnvironment.shared.container)
        .backgroundTask(.appRefresh(AppEnvironment.refreshID)) {
            let environment = await AppEnvironment.shared
            await environment.backgroundReminderRefresh()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase != .inactive { AppEnvironment.shared.noteUse(inFront: phase == .active) }
            if phase == .background { AppEnvironment.shared.requestReminderRefresh() }
            guard phase == .active else { return }
            // Back-fill on launch and on every return to the app (SCIENCE.md 3.1).
            AppEnvironment.shared.rests.reconcile()
            Task {
                try? await AppEnvironment.shared.runDetection()
                NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
            }
        }
    }
}

extension AppEnvironment {
    nonisolated static let refreshID = "com.jasonliang.sleep.reminders"

    func requestReminderRefresh() {
        let scheduler = BGTaskScheduler.shared
        guard reminders.usesSystemCenter else { return }
        guard reminders.enabled, reminders.access == .allowed else {
            scheduler.cancel(taskRequestWithIdentifier: Self.refreshID)
            return
        }
        // When bedtime clears the queue, ask for a chance to detect waking near
        // the target instead of leaving the entire next waking day unscheduled.
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        let now = Date.now
        let open = try? manual.openEntry()?.start
        request.earliestBeginDate = Self.nextReminderRefresh(now: now, bedtime: open,
                                                            target: settings().sleepNeedHours)
        do { try scheduler.submit(request) }
        catch { reminders.backgroundUnavailable = true; return }
        reminders.backgroundUnavailable = false
    }

    static func nextReminderRefresh(now: Date, bedtime: Date?, target: Double) -> Date {
        guard let bedtime else { return now.addingTimeInterval(24 * 3600) }
        // Scheduling policy only. A retry never closes a sleep entry or assumes waking.
        return max(now.addingTimeInterval(3600), bedtime.addingTimeInterval(target * 3600))
    }

    func backgroundReminderRefresh() async {
        guard reminders.enabled else { return }
        await reminders.checkAccess()
        requestReminderRefresh()
        guard reminders.access == .allowed else {
            await reminders.refresh(nil, paused: false, calendar: .current)
            return
        }
        guard !Task.isCancelled else { return }
        try? await runDetection()
        guard !Task.isCancelled else { return }
        await refreshReminders()
    }
}
