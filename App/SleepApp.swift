import SwiftData
import SwiftUI

@main
struct SleepApp: App {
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
    }
}
