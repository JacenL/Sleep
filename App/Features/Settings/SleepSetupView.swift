import SwiftUI
import SleepScience

struct SetupButton: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        Button("Personalize sleep", systemImage: "slider.horizontal.3") { dashboard.showSetup = true }
            .disabled(dashboard.planError != nil)
    }
}

/// Optional, repeatable setup. Until Save the answers are a local draft.
/// Source permissions are independent choices after saving the plan.
struct SleepSetupView: View {
    private enum Step { case morning, target, tracking }
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var step = Step.morning
    @State private var preferences: SleepPlan.Preferences
    @State private var target: Double
    @State private var model: SleepDataViewModel
    @State private var error: String?

    init(data: Dashboard.Snapshot, environment: AppEnvironment) {
        var draft = data.preferences
        if draft.fixedWake == nil && draft.usualWake == nil && data.plan.routine.isDefault {
            draft.usualWake = data.plan.routine.wake
        }
        _preferences = State(initialValue: draft)
        _target = State(initialValue: data.plan.targetHours)
        _model = State(initialValue: SleepDataViewModel(env: environment))
    }

    var body: some View {
        NavigationStack {
            if let data = dashboard.snapshot {
                List {
                    switch step {
                    case .morning: morning(data.plan)
                    case .target: nightlyTarget(data.plan)
                    case .tracking: tracking
                    }
                }
                .id(step)
                .scrollContentBackground(.hidden)
                .background(Palette.background)
                .navigationTitle("Personalize sleep")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if step == .target {
                            Button("Back") { step = .morning }
                        } else if step == .morning {
                            Button("Cancel") { dismiss() }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        switch step {
                        case .morning: Button("Next") { step = .target }
                        case .target: Button("Save") { save() }.disabled(dashboard.planError != nil)
                        case .tracking: Button("Done") { dismiss() }
                        }
                    }
                }
            }
        }
        .alert("Couldn’t update settings", isPresented: .constant(error != nil || model.errorMessage != nil)) {
            Button("OK") { error = nil; model.errorMessage = nil }
        } message: { Text(error ?? model.errorMessage ?? "") }
    }

    @ViewBuilder private func morning(_ plan: SleepPlan) -> some View {
        Section {
            intro("sunrise.fill", "When do you wake up?",
                  "Start with your usual routine or choose a wake time you need to keep. Sleep uses this to plan bedtime. Energy predictions use your sleep history.")
            Toggle("Follow my routine", isOn: Binding(
                get: { preferences.fixedWake == nil },
                set: { follow in
                    if follow {
                        if plan.routine.isDefault && preferences.usualWake == nil {
                            preferences.usualWake = preferences.fixedWake
                        }
                        preferences.fixedWake = nil
                    } else { preferences.fixedWake = preferences.defaultWake(for: plan) }
                }
            ))
            if preferences.fixedWake != nil {
                LocalTimePicker(title: "Fixed wake time", time: Binding(
                    get: { preferences.fixedWake ?? plan.routine.wake }, set: { preferences.fixedWake = $0 }
                ))
            } else if plan.routine.isDefault || preferences.usualWake != nil {
                LocalTimePicker(title: plan.routine.isDefault ? "Usual wake time" : "If history is limited", time: Binding(
                    get: { preferences.usualWake ?? plan.routine.wake }, set: { preferences.usualWake = $0 }
                ))
            }
        } footer: {
            if preferences.fixedWake != nil {
                Text("This time stays fixed even if your recent wake times change.")
            } else if plan.routine.isDefault {
                Text("We’ll use this time until five nights in the last 14 days have a main sleep interval. Then we’ll follow your median wake time.")
            } else {
                Text("Your median wake time is \(plan.routine.wake.description) across \(plan.nightsUsed) recent nights. It updates as you log sleep.")
            }
        }
        WeekdayWakeSection(preferences: $preferences, plan: plan)
    }

    @ViewBuilder private func nightlyTarget(_ plan: SleepPlan) -> some View {
        Section {
            intro("moon.stars.fill", "How much sleep do you want?",
                  "Choose a nightly target. Changing it also recalculates your sleep debt and predicted energy.")
            Stepper(value: $target, in: DisplayConventions.sleepNeedRangeHours, step: 0.25) {
                LabeledContent("Nightly target", value: Formatting.duration(target * 3600))
            }
        } footer: {
            Text("For adults aged 18–60, the general recommendation is at least seven hours regularly. Your individual need can vary.")
        }
        if let night = plan.week(preferences, previewTargetHours: target).first {
            Section {
                PlanTimes(night: night)
                LabeledContent("Wind down", value: Formatting.moment(night.windDown))
                if plan.allowanceMinutes > 0 {
                    LabeledContent("Time to fall asleep", value: "\(plan.allowanceMinutes) min")
                }
            } header: { Text("Next planned night") }
            footer: {
                if night.bed < Date.now {
                    Text("This bedtime has passed. Less than the planned time remains before waking.")
                } else {
                    Text("We count back from wake time to leave room for your target. Saving this plan won’t set an alarm or add sleep to your log.")
                }
            }
        }
    }

    @ViewBuilder private var tracking: some View {
        Section {
            intro("checkmark.circle.fill", "Your plan is saved",
                  "Choose how to track nights. You can skip this step and add sleep by hand in the Sleep tab.")
        }
        Section {
            if model.hasLoaded {
                SleepSourceControls(model: model)
            } else if model.errorMessage == nil {
                ProgressView("Checking available sources")
            }
        } header: { Text("Optional sources") }
        footer: { Text("You can change these choices later in Sleep data. Sleep keeps your history on this iPhone.") }
        .task { await model.load() }
    }

    private func intro(_ symbol: String, _ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(Palette.sleep).accessibilityHidden(true)
            Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(Palette.secondaryText)
        }
        .padding(.vertical, 8)
    }

    private func save() {
        do {
            try dashboard.environment.saveWakePreferences(preferences, targetHours: target)
            step = .tracking
            Task { await dashboard.refresh() }
        } catch { self.error = error.localizedDescription }
    }
}
