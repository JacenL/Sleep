import SleepScience
import SwiftUI

/// One place for everything that changes how the app works. Opened from the gear on every tab.
struct SettingsView: View {
    @Environment(Dashboard.self) private var dashboard
    @State var model: SleepDataViewModel
    @AppStorage(CatCoat.key) private var cat = CatCoat.grey.rawValue

    var body: some View {
        CozyList {
            Section {
                SleepSourceControls(model: model)
            } header: { ListCaption { Text("Tracking") } } footer: { ListCaption {
                Text("Nights are estimated time in bed, from when your phone lay still. In the evening, having Sleep open counts as being up.")
            } }
            Section {
                Button {
                    Task { await model.toggleTracking() }
                } label: {
                    HStack(spacing: Spacing.m) {
                        RowSymbol(model.openBedtime == nil ? "moon.zzz.fill" : "sun.horizon.fill", tint: model.openBedtime == nil ? Palette.sleep : Palette.secondaryText)
                        Text(model.openBedtime == nil ? "Going to sleep" : "I'm awake")
                            .foregroundStyle(.primary)
                    }
                }
                if let bedtime = model.openBedtime {
                    Text("Bedtime logged at \(Formatting.time(bedtime))").foregroundStyle(Palette.secondaryText)
                }
            } footer: { ListCaption {
                Text("Optional. It tells Sleep you were still up until then, for nights when your phone lies still first. You don’t need to tap again when you wake up.")
            } }
            Section {
                Stepper(value: $model.sleepNeed, in: DisplayConventions.sleepNeedRangeHours, step: 0.25) {
                    LabeledContent("Nightly target", value: Formatting.duration(model.sleepNeed * 3600))
                }
                Stepper(value: $model.fallAsleepMinutes, in: 0...60, step: 5) {
                    LabeledContent("Time to fall asleep", value: model.fallAsleepMinutes == 0 ? "None" : "\(model.fallAsleepMinutes) min")
                }
                SetupButton()
            } header: { ListCaption { Text("You") } } footer: { ListCaption {
                Text("Your target changes the debt and the energy forecast. The app can’t measure how much sleep you need. Time to fall asleep comes off the start of each detected or logged night.")
            } }
            Section {
                ReminderLink(environment: model.env)
                Picker(selection: $cat) {
                    ForEach(CatCoat.allCases) { Text($0.title).tag($0.rawValue) }
                    Divider()
                    Text("No cat").tag("none")
                } label: {
                    Label { Text("Cat on Today") } icon: { Image(systemName: "cat").foregroundStyle(Palette.accent) }
                }
                .accessibilityIdentifier("cat-picker")
            }
            Section(titled: "Your data") {
                HistoryLink()
                NavigationLink { SleepDataView(model: SleepDataViewModel(env: model.env)) } label: {
                    Label { Text("Sleep log") } icon: {
                        Image(systemName: "list.bullet").foregroundStyle(Palette.accent)
                    }
                }
                NavigationLink { YourDataView(environment: model.env) } label: {
                    Label { Text("Export or delete data") } icon: {
                        Image(systemName: "externaldrive").foregroundStyle(Palette.accent)
                    }
                }
            }
            Section {
                NavigationLink {
                    TrackingChecksView(model: TrackingChecks(environment: model.env))
                } label: {
                    Label { Text("Check phone estimates") } icon: {
                        Image(systemName: "iphone").foregroundStyle(Palette.accent)
                    }
                }
                MethodLink()
            } header: { ListCaption { Text("How it works") } } footer: { ListCaption {
                Text("Everything stays on this iPhone. No account, no ads, no analytics.")
            } }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(KeepsSleepDataFresh(model: model))
    }
}

/// Loads the shared model, reloads it when the log changes elsewhere, and reports its errors.
struct KeepsSleepDataFresh: ViewModifier {
    let model: SleepDataViewModel

    func body(content: Content) -> some View {
        content
            .alert("Something went wrong", isPresented: .constant(model.errorMessage != nil)) {
                Button("OK") { model.errorMessage = nil }
            } message: { Text(model.errorMessage ?? "") }
            .task { await model.load() }
            .refreshable { await model.load() }
            .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { change in
                guard change.object as? SleepDataViewModel !== model else { return }
                Task { await model.load() }
            }
    }
}

#Preview("Typical data") {
    let environment = AppEnvironment.preview(.empty, motion: .sampleWeek(endingAt: .now, calendar: .current))
    NavigationStack { SettingsView(model: SleepDataViewModel(env: environment)) }.environment(Dashboard(environment: environment))
}

#Preview("No data") {
    let environment = AppEnvironment.preview(.empty)
    NavigationStack { SettingsView(model: SleepDataViewModel(env: environment)) }.environment(Dashboard(environment: environment))
}

#Preview("Permission denied") {
    let motion = FakeMotionHistoryProvider()
    motion.authorization = .denied
    let environment = AppEnvironment.preview(.empty, motion: motion)
    return NavigationStack { SettingsView(model: SleepDataViewModel(env: environment, healthAccessOverride: .requested)) }
        .environment(Dashboard(environment: environment))
}
