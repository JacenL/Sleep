import SwiftUI

/// M0 shell. Content arrives in M4; until then it links to the M2 data screen.
struct SleepView: View {
    var environment: AppEnvironment = .shared

    var body: some View {
        ScreenScaffold(title: "Sleep") {
            Card {
                Text("Your sleep timeline and calendar will appear here.")
                    .foregroundStyle(.secondary)
            }
        }
        .toolbar {
            NavigationLink {
                SleepDataView(model: SleepDataViewModel(env: environment))
            } label: {
                Label("Sleep data", systemImage: "list.bullet")
            }
        }
    }
}

#Preview {
    NavigationStack { SleepView(environment: .preview()) }
}
