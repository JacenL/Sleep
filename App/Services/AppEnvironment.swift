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
            return .preview(history)
        }
        #endif
        return AppEnvironment(container: Persistence.shared, healthKit: HealthKitSleepStore(),
                              motion: CoreMotionHistoryProvider())
    }()

    let container: ModelContainer
    let manual: ManualSleepStore
    let healthKit: HealthKitSleepStore?
    let motion: any MotionHistoryProvider
    let combined: CombinedSleepStore

    init(container: ModelContainer, healthKit: HealthKitSleepStore?, motion: any MotionHistoryProvider,
         extraStores: [any SleepStore] = []) {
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

    /// Environment for previews and tests: in-memory storage, no HealthKit, scripted motion.
    static func preview(_ history: FixtureSleepStore.History = .regular,
                        motion: FakeMotionHistoryProvider = FakeMotionHistoryProvider()) -> AppEnvironment {
        AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: motion,
                       extraStores: [FixtureSleepStore(history)])
    }
}
