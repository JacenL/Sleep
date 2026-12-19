import SwiftUI
import SleepScience

struct SleepPlanLink: View {
    @Environment(Dashboard.self) private var dashboard
    let data: Dashboard.Snapshot

    var body: some View {
        if let error = dashboard.planError {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Couldn’t load sleep plan").font(.headline)
                    Text(error).font(.footnote)
                    Button("Try again") { Task { await dashboard.refresh() } }
                }
            }
        } else { link }
    }

    private var link: some View {
        NavigationLink {
            SleepPlanView(preferences: data.preferences)
        } label: {
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        CardTitle("Sleep plan")
                        Spacer()
                        Chevron()
                    }
                    if let next = data.plan.week(data.preferences).first {
                        NightPath(night: next)
                        HStack(spacing: 6) {
                            Image(systemName: "moon.stars")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Palette.sleep)
                                .accessibilityHidden(true)
                            Text((next.source == .recent ? "Based on your recent wake times" :
                                    next.source == .usual ? "Based on your usual wake time from setup" : "Based on your chosen wake time")
                                 + " · wind down " + Formatting.moment(next.windDown))
                                .font(.footnote).foregroundStyle(Palette.secondaryText)
                        }
                    } else {
                        Text("Choose a wake time to plan your next night.").foregroundStyle(Palette.secondaryText)
                    }
                }
                .multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("sleep-plan")
    }
}

/// Bed to wake, with the length of the night between them.
private struct NightPath: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    let night: SleepPlan.Night

    var body: some View {
        if size.isAccessibilitySize { PlanTimes(night: night) } else {
            HStack(alignment: .center, spacing: Spacing.m) {
                stop("Bed", night.bed, .leading)
                HStack(spacing: 6) {
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.sleep.opacity(0.45), Palette.sleep.opacity(0.22)], startPoint: .leading, endPoint: .trailing))
                        .frame(height: 3)
                    Text(Formatting.duration(night.wake.timeIntervalSince(night.bed)))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Palette.sleep)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Palette.inset, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(scheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x171E34).opacity(0.06), lineWidth: 0.5)
                        }
                        .fixedSize()
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.sleep.opacity(0.22), Palette.energyHigh.opacity(0.45)], startPoint: .leading, endPoint: .trailing))
                        .frame(height: 3)
                }
                stop("Wake", night.wake, .trailing)
            }
        }
    }

    private func stop(_ label: String, _ date: Date, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 2) {
            Text(Formatting.time(date)).font(Typography.statNumeral)
            Text("\(label) · \(date.formatted(.dateTime.weekday(.abbreviated)))").font(.caption).foregroundStyle(Palette.secondaryText)
        }.fixedSize().accessibilityElement(children: .combine)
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
        VStack(alignment: .leading, spacing: 3) {
            Text("\(label) · \(Formatting.day(date))").font(.caption).foregroundStyle(Palette.secondaryText)
            Text(Formatting.time(date)).font(.title3.weight(.semibold)).monospacedDigit()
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
                Section {
                    if let next = week.first {
                        NightPath(night: next)
                            .padding(.vertical, Spacing.xs)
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
                } header: { Text("Next planned night") }
                footer: {
                    Text("We count back from wake time using your target and any time you allow for falling asleep. Edit both in Settings. This plan doesn’t set an alarm or change your forecast.")
                }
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
                } header: { Text("When do you want to wake up?") }
                footer: {
                    if preferences.fixedWake != nil {
                        Text("Your chosen time stays fixed as your routine changes. Turn on automatic timing to follow your recent wake times again.")
                    } else if plan.routine.isDefault {
                        Text("Automatic timing starts with five recorded nights in the last 14 days. You have \(plan.nightsUsed) of 5.")
                    } else {
                        Text("Median wake time · \(plan.routine.wake.description) across \(plan.nightsUsed) nights in the last 14 days. This updates as your routine changes.")
                        if plan.includesEstimates { Text("Includes estimated time in bed.") }
                    }
                }
                WeekdayWakeSection(preferences: $preferences, plan: plan)
                if week.count > 1 {
                    Section("Rest of the week") {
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
        } footer: {
            Text("Choose the day you wake up. For example, a Monday wake time can change Sunday’s bedtime.")
        }
    }
}
