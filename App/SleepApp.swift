import SwiftData
import SwiftUI

@main
struct SleepApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // HealthKit background delivery only reaches the app if the observer is registered at every launch.
        let env = AppEnvironment.shared
        env.healthKit?.onChange = {
            NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
        }
        env.healthKit?.startObserving()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(AppEnvironment.shared.container)
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            // Back-fill on launch and on every return to the app (SCIENCE.md 3.1).
            Task {
                try? await AppEnvironment.shared.runDetection()
                NotificationCenter.default.post(name: .sleepDataChanged, object: nil)
            }
        }
    }
}
