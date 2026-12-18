import AppIntents
import Foundation

/// "Log bedtime", for a Shortcuts automation such as "When Sleep Focus turns on". Runs without opening the app.
struct LogBedtimeIntent: AppIntent {
    static let title: LocalizedStringResource = "Log bedtime"
    static let description = IntentDescription("Records that you are going to bed now. Your phone’s motion finds when you get up.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = try AppEnvironment.shared.manual.logBedtime(at: .now)
        await AppEnvironment.shared.refreshReminders()
        NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
        switch result {
        case .started: return .result(dialog: "Bedtime logged.")
        case .replacedOpenBedtime: return .result(dialog: "Bedtime updated.")
        }
    }
}

/// "Log wake-up", for a Shortcuts automation such as "When my alarm is stopped".
struct LogWakeUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Log wake-up"
    static let description = IntentDescription("Records that you woke up now, closing the bedtime logged earlier.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = try AppEnvironment.shared.manual.logWakeUp(at: .now)
        await AppEnvironment.shared.refreshReminders()
        NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
        switch result {
        case .logged: return .result(dialog: "Wake-up logged.")
        case .discardedTooLong:
            return .result(dialog: "That bedtime was too long ago, so it was dropped and phone motion will be used.")
        case .ignoredNoOpenBedtime: return .result(dialog: "No bedtime was logged, so nothing was recorded.")
        }
    }
}

struct SleepShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogBedtimeIntent(), phrases: ["Log bedtime in \(.applicationName)"],
                    shortTitle: "Log bedtime", systemImageName: "bed.double")
        AppShortcut(intent: LogWakeUpIntent(), phrases: ["Log wake-up in \(.applicationName)"],
                    shortTitle: "Log wake-up", systemImageName: "sun.horizon")
    }
}

extension Notification.Name {
    /// Posted on the main thread whenever the app's own sleep records change outside a view model.
    static let sleepDataChanged = Notification.Name("SleepDataChanged")
}
