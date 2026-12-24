import SwiftUI
import SleepScience

/// Tonight, or the next planned night: the stitches it would add, still empty.
struct SleepPlanLink: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var size
    let data: Dashboard.Snapshot
    /// Where the night falls on the page's own clock. Without it the night is centred on its own.
    var band: Range<Double>?

    var body: some View {
        if let error = dashboard.planError {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("Couldn’t load sleep plan").font(.headline)
                Text(error).font(.footnote)
                Button("Try again") { Task { await dashboard.refresh() } }.frame(minHeight: 44)
            }
        } else { link }
    }

    private var link: some View {
        NavigationLink {
            SleepPlanView(preferences: data.preferences)
        } label: {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if let next = data.plan.week(data.preferences).first {
                    PlannedBand(span: band ?? 0.2..<0.8).padding(.horizontal, -Spacing.screenMargin)
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    layout {
                        Text(Calendar.current.isDateInToday(next.bed) || next.bed < data.createdAt ? "Tonight" : "Next night").font(Typography.rowNumeral)
                        Text(Formatting.time(next.bed) + " to " + Formatting.time(next.wake))
                            .font(.subheadline.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                        if !size.isAccessibilitySize { Spacer(minLength: 0) }
                        Text(Formatting.duration(next.wake.timeIntervalSince(next.bed))).font(Typography.rowNumeral)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text(next.source == .recent ? "Based on your recent wake times" :
                                next.source == .usual ? "Based on your usual wake time from setup" : "Based on your chosen wake time")
                        Spacer(minLength: Spacing.s)
                        Text("Sleep plan").fontWeight(.semibold).foregroundStyle(Palette.accent)
                        Chevron()
                    }
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                } else {
                    RunningStitch().padding(.bottom, Spacing.m)
                    HStack { BlockTitle("Sleep plan"); Spacer(); Chevron() }
                    Text("Choose a wake time to plan your next night.").foregroundStyle(Palette.secondaryText)
                }
            }
            .multilineTextAlignment(.leading).foregroundStyle(Color.primary).contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sleep-plan")
    }
}

struct PlanTimes: View {
    let night: SleepPlan.Night

    var body: some View {
        // Dates vary in length by language and text size, so let the width decide.
        ViewThatFits(in: .horizontal) {
            HStack {
                time("Bed", night.bed)
                Spacer(minLength: Spacing.l)
                time("Wake", night.wake)
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                time("Bed", night.bed)
                time("Wake", night.wake)
            }
        }
        if ClockTime(of: night.wake, in: .current) != night.requestedWake {
            Text("Adjusted for the clock change.").font(.footnote)
        }
    }

    private func time(_ label: String, _ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(label) · \(Formatting.day(date))").font(.caption).foregroundStyle(Palette.secondaryText)
            Text(Formatting.time(date)).font(Typography.statNumeral)
        }.fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
}

private struct SleepPlanView: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State var preferences: SleepPlan.Preferences
    @State private var problem: String?
    @State private var saving = false

    var body: some View {
        CozyList {
            if let data = dashboard.snapshot {
                let plan = data.plan
                let week = plan.week(preferences)
                if let next = week.first, data.forecast != nil {
                    Section {
                        let day = Calendar.current.component(.weekday, from: next.wake), hasOwnTime = preferences.weekdayWakes[day] != nil
                        TonightTrial(data: data, planned: next, exception: hasOwnTime ? Calendar.current.weekdaySymbols[day - 1] : nil,
                                     isUnsaved: preferences != data.preferences) { time in
                            if hasOwnTime { preferences.weekdayWakes[day] = time } else { preferences.fixedWake = time }
                        }
                            .listRowInsets(EdgeInsets(top: Spacing.s, leading: 0, bottom: Spacing.l, trailing: 0))
                            .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    }
                }
                Section {
                    if let next = week.first {
                        PlanTimes(night: next).padding(.vertical, Spacing.xs)
                        LabeledContent("Wind down", value: Formatting.moment(next.windDown))
                        if next.bed < Date.now {
                            Text("This bedtime has passed. Less than the planned time remains before waking.")
                                .font(.footnote).foregroundStyle(Palette.secondaryText)
                        }
                    } else {
                        Text("Set a wake time to see when to get into bed.")
                        Button("Choose a wake time", systemImage: "clock") {
                            preferences.fixedWake = plan.routine.wake
                        }
                    }
                    LabeledContent("Nightly target", value: Formatting.duration(plan.targetHours * 3600))
                    if plan.allowanceMinutes > 0 {
                        LabeledContent("Time to fall asleep", value: "\(plan.allowanceMinutes) min")
                    }
                } header: { ListCaption { Text("Your plan") } }
                footer: { ListCaption {
                    Text("We count back from wake time using your target and any time you allow for falling asleep. Edit both in Settings. This plan doesn’t set an alarm or change your forecast.")
                } }
                Section {
                    Toggle("Follow my recent wake time", isOn: Binding(
                        get: { preferences.fixedWake == nil },
                        set: { preferences.fixedWake = $0 ? nil : preferences.defaultWake(for: plan) }
                    )).accessibilityIdentifier("follow-wake")
                    if preferences.fixedWake != nil {
                        LocalTimePicker(title: "Wake at", time: fixedTime(plan))
                    } else if let usual = preferences.usualWake {
                        LocalTimePicker(title: "If history is limited", time: Binding(
                            get: { preferences.usualWake ?? usual }, set: { preferences.usualWake = $0 }
                        ))
                        Button("Remove fallback time") { preferences.usualWake = nil }
                    }
                } header: { ListCaption { Text("When do you want to wake up?") } }
                footer: { ListCaption {
                    if preferences.fixedWake != nil {
                        Text("Your chosen time stays fixed as your routine changes. Turn on automatic timing to follow your recent wake times again.")
                    } else if plan.routine.isDefault {
                        Text("Automatic timing starts with five recorded nights in the last 14 days. You have \(plan.nightsUsed) of 5.")
                    } else {
                        Text("Median wake time · \(plan.routine.wake.description) across \(plan.nightsUsed) nights in the last 14 days. This updates as your routine changes.")
                        if plan.includesEstimates { Text("Includes estimated time in bed.") }
                    }
                } }
                WeekdayWakeSection(preferences: $preferences, plan: plan)
                if week.count > 1 {
                    Section(titled: "Rest of the week") {
                        ForEach(week.dropFirst(), id: \.wake) { night in
                            VStack(alignment: .leading, spacing: 5) {
                                PlanTimes(night: night)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
        .navigationTitle("Sleep plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Save") {
                do {
                    try dashboard.environment.saveWakePreferences(preferences)
                    saving = true
                    Task {
                        await dashboard.refresh()
                        dismiss()
                    }
                } catch { problem = error.localizedDescription }
            }
            .disabled(saving || dashboard.planError != nil || preferences == dashboard.snapshot?.preferences)
        }
        .alert("Couldn’t save schedule", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private func fixedTime(_ plan: SleepPlan) -> Binding<ClockTime> {
        Binding(get: { preferences.fixedWake ?? plan.routine.wake }, set: { preferences.fixedWake = $0 })
    }
}

struct LocalTimePicker: View {
    let title: String
    @Binding var time: ClockTime

    // A neutral reference day keeps a recurring time editable even on the day of a DST gap.
    private let calendar = Calendar(identifier: .gregorian)
    var body: some View {
        DatePicker(title, selection: Binding(
            get: { time.on(day: Date(timeIntervalSinceReferenceDate: 0), in: calendar)! },
            set: { time = ClockTime(of: $0, in: calendar) }
        ), displayedComponents: .hourAndMinute)
    }
}

#Preview {
    let dashboard = Dashboard(environment: .preview())
    NavigationStack { SleepPlanView(preferences: .init()) }
        .environment(dashboard)
        .task { await dashboard.refresh() }
}

extension SleepPlan.Preferences {
    func defaultWake(for plan: SleepPlan) -> ClockTime {
        fixedWake ?? (plan.routine.isDefault ? usualWake : nil) ?? plan.routine.wake
    }
}

struct WeekdayWakeSection: View {
    @Binding var preferences: SleepPlan.Preferences
    let plan: SleepPlan

    private var weekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return Array(first...7) + Array(1..<first)
    }

    var body: some View {
        Section {
            DisclosureGroup("Different times by day") {
                ForEach(weekdays, id: \.self) { day in
                    let name = Calendar.current.weekdaySymbols[day - 1]
                    Toggle(name, isOn: Binding(
                        get: { preferences.weekdayWakes[day] != nil },
                        set: { preferences.weekdayWakes[day] = $0 ? preferences.defaultWake(for: plan) : nil }
                    ))
                    if let chosen = preferences.weekdayWakes[day] {
                        LocalTimePicker(title: "\(name) wake", time: Binding(
                            get: { preferences.weekdayWakes[day] ?? chosen },
                            set: { preferences.weekdayWakes[day] = $0 }
                        ))
                    }
                }
            }
            if !preferences.weekdayWakes.isEmpty {
                Button("Clear weekday exceptions") { preferences.weekdayWakes = [:] }
            }
        } footer: { ListCaption {
            Text("Choose the day you wake up. For example, a Monday wake time can change Sunday’s bedtime.")
        } }
    }
}
