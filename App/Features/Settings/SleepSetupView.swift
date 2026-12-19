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
    private enum Step: Int, CaseIterable {
        case morning, rhythm, target, tracking

        var sky: SkyMoment {
            switch self {
            case .morning: .dawn
            case .rhythm: .dusk
            case .target: .night
            case .tracking: .day
            }
        }
    }

    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = Step.morning
    @State private var preferences: SleepPlan.Preferences
    @State private var answers: SetupAnswers
    /// "Not sure" is an answer too, so it needs its own selected state.
    @State private var rhythmAnswered: Bool
    @State private var model: SleepDataViewModel
    @State private var error: String?

    init(data: Dashboard.Snapshot, environment: AppEnvironment) {
        var draft = data.preferences
        if draft.fixedWake == nil && draft.usualWake == nil && data.plan.routine.isDefault {
            draft.usualWake = data.plan.routine.wake
        }
        _preferences = State(initialValue: draft)
        _answers = State(initialValue: SetupAnswers(targetHours: data.plan.targetHours, fallAsleepMinutes: data.plan.allowanceMinutes,
                                                    circadianType: data.circadianType))
        _rhythmAnswered = State(initialValue: data.circadianType != nil)
        _model = State(initialValue: SleepDataViewModel(env: environment))
    }

    var body: some View {
        NavigationStack {
            if let data = dashboard.snapshot {
                CozyList {
                    switch step {
                    case .morning: morning(data.plan)
                    case .rhythm: rhythm
                    case .target: nightlyTarget(data.plan)
                    case .tracking: tracking
                    }
                }
                .id(step)
                .navigationTitle("Personalize sleep")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if step == .target || step == .rhythm {
                            Button("Back") {
                                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                                    step = step == .target ? .rhythm : .morning
                                }
                            }
                        } else if step == .morning {
                            Button("Cancel") { dismiss() }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        switch step {
                        case .morning:
                            Button("Next") {
                                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { step = .rhythm }
                            }
                        case .rhythm:
                            Button("Next") {
                                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { step = .target }
                            }
                        case .target:
                            Button("Save") { save() }.disabled(dashboard.planError != nil)
                        case .tracking:
                            Button("Done") { dismiss() }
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
                  "Think of a stretch of free nights with no alarm. How long do you sleep once you’ve caught up? Your debt and predicted energy both use this.")
            Stepper(value: $answers.targetHours, in: DisplayConventions.sleepNeedRangeHours, step: 0.25) {
                LabeledContent("Nightly target", value: Formatting.duration(answers.targetHours * 3600))
            }
            Stepper(value: $answers.fallAsleepMinutes, in: 0...60, step: 5) {
                LabeledContent("Time to fall asleep", value: answers.fallAsleepMinutes == 0 ? "None" : "\(answers.fallAsleepMinutes) min")
            }
        } footer: {
            Text("Not sure? Keep 8 hours. At least seven is the general advice for ages 18 to 60, and needs vary. Time to fall asleep comes off the start of nights your phone detects or you log at bedtime.")
        }
        if let night = plan.week(preferences, previewTargetHours: answers.targetHours).first {
            Section {
                PlanTimes(night: night)
                LabeledContent("Wind down", value: Formatting.moment(night.windDown))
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
        footer: { Text("You can change these choices later in Settings. Sleep keeps your history on this iPhone.") }
        .task { await model.load() }
    }

    private var rhythm: some View {
        Section {
            intro("sun.horizon.fill", "Are you a morning or evening person?",
                  "Picture a week with nothing planned. When would you naturally go to bed and get up?")
            ForEach(IngreCircadianType.allCases, id: \.self) { type in
                let tint: Color = (type == .morning || type == .intermediate) ? Palette.energyHigh : Palette.sleep
                choice(type.title, type.symbol, tint: tint, selected: rhythmAnswered && answers.circadianType == type) {
                    answers.circadianType = type
                }
            }
            choice("Not sure", "questionmark", tint: Palette.secondaryText, selected: rhythmAnswered && answers.circadianType == nil) {
                answers.circadianType = nil
            }
        } footer: {
            Text("This moves your predicted peak earlier or later. In the study behind the energy model, asking this made predictions a little more accurate. If you’re not sure, we’ll use your sleep times instead.")
        }
        .sensoryFeedback(.selection, trigger: answers.circadianType)
    }

    private func choice(_ title: String, _ symbol: String, tint: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                action()
                rhythmAnswered = true
            }
        } label: {
            HStack(spacing: Spacing.m) {
                IconBadge(systemName: symbol, tint: selected ? Palette.accent : tint, size: 34, symbolSize: 15)
                Text(title).foregroundStyle(Color.primary).fontWeight(selected ? .semibold : .regular)
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Palette.accent)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func intro(_ symbol: String, _ title: String, _ text: String) -> some View {
        let sky = Sky(step.sky)
        return VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? sky.glow : .white.opacity(0.24))
                        .frame(height: 5)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")

            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(sky.glow)
                .frame(width: 52, height: 52)
                .background(.white.opacity(0.12), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.75))
                .padding(.top, Spacing.xs)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .foregroundStyle(.white.opacity(0.88))
            }
        }
        .padding(Spacing.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SkyBackground(sky: sky, starDepth: 0.85))
        .listRowInsets(EdgeInsets())
    }

    private func save() {
        do {
            try dashboard.environment.saveWakePreferences(preferences, answers: answers)
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                step = .tracking
            }
            Task { await dashboard.refresh() }
        } catch { self.error = error.localizedDescription }
    }
}
