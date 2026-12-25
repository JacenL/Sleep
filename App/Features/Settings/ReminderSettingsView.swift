import SleepScience
import SwiftUI

struct ReminderLink: View {
    let environment: AppEnvironment
    var body: some View {
        NavigationLink {
            ReminderSettingsView(environment: environment)
        } label: {
            Label("Reminders", systemImage: "bell")
        }
    }
}

struct ReminderSettingsView: View {
    let environment: AppEnvironment
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var draft: ReminderPreferences
    @State private var saving = false
    @State private var problem: String?
    private var scheduler: NotificationScheduler { environment.reminders }
    private var hasChanges: Bool { draft != scheduler.preferences }

    init(environment: AppEnvironment) {
        self.environment = environment
        _draft = State(initialValue: environment.reminders.preferences)
    }

    var body: some View {
        CozyList {
            status
            Section {
                eventToggle(.windDown)
                eventToggle(.dailyPeak)
                eventToggle(.lowEnergy)
                DisclosureGroup("Other predicted events") {
                    eventToggle(.morningPeak)
                    eventToggle(.afternoonDip)
                    eventToggle(.eveningPeak)
                    Text("These reminders appear only when the curve has a distinct peak or dip.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            } header: { ListCaption { Text("Remind me about") } }
            footer: { ListCaption {
                Text("Wind-down is 90 minutes before bedtime. Energy times are predictions and can shift as new sleep data arrives.")
            } }
            checkIns
            quietHours
            upcoming
            if draft.wantsNotifications {
                Section {
                    Button("Turn off all reminders") {
                        draft.enabled = []
                        draft.checkInsPerDay = 0
                        save()
                    }
                }
            }
            #if DEBUG && targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "reminderDeliveryTest") {
                Section {
                    Button("Test simulator delivery") {
                        Task {
                            do { try await scheduler.testDelivery() }
                            catch { problem = error.localizedDescription }
                        }
                    }
                    if scheduler.probeReceived { Text("Simulator received reminder") }
                }
            }
            #endif
        }
        .disabled(saving)
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Save") { save() }
                .disabled(saving || !hasChanges)
        }
        .task(id: phase) {
            guard phase == .active else { return }
            await scheduler.checkAccess()
            await environment.refreshReminders()
        }
        .alert("Couldn’t save reminders", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    @ViewBuilder private var status: some View {
        Section {
            if scheduler.access == .denied {
                HStack(spacing: Spacing.m) {
                    RowSymbol("bell.slash.fill", tint: Palette.secondaryText)
                    Text("Notifications are off in iOS")
                }
                Button("Open notification settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            } else if scheduler.access == .unknown && scheduler.enabled {
                HStack(spacing: Spacing.m) {
                    RowSymbol("bell.badge", tint: Palette.secondaryText)
                    Text("iOS hasn’t been asked yet")
                }
                Button("Allow notifications") {
                    Task {
                        do {
                            try await scheduler.allowNotifications()
                            await environment.refreshReminders()
                            environment.requestReminderRefresh()
                        } catch { problem = error.localizedDescription }
                    }
                }
                .accessibilityIdentifier("allow-notifications")
            } else if scheduler.paused && scheduler.enabled {
                HStack(spacing: Spacing.m) {
                    RowSymbol("bed.double.fill", tint: Palette.sleep)
                    Text("Paused until Sleep detects a wake or you log one")
                }
            } else if !scheduler.enabled {
                HStack(spacing: Spacing.m) {
                    RowSymbol("bell.slash", tint: Palette.secondaryText)
                    Text("Reminders are off")
                }
            } else {
                HStack(spacing: Spacing.m) {
                    RowSymbol("bell.badge.fill", tint: Palette.accent)
                    Text("Reminders are on")
                }
            }
            if scheduler.access == .allowed, let warning = scheduler.deliveryWarning {
                Text(warning).font(.subheadline)
                Button("Open notification settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
            if scheduler.access == .allowed, scheduler.enabled, scheduler.usesSystemCenter || UserDefaults.standard.bool(forKey: "reminderDeliveryTest") {
                Button("Send a test check-in") {
                    Task {
                        do { try await scheduler.testCheckIn() }
                        catch { problem = error.localizedDescription }
                    }
                }
                if let status = scheduler.checkTestStatus {
                    Text(status).font(.footnote)
                    Text("No banner? Focus can silence alerts even when Sleep receives them. To allow alerts during Do Not Disturb, add Sleep to its allowed apps in iPhone Settings → Focus.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
            }
            if let error = scheduler.error {
                Text(error).font(.footnote)
                Button("Try again") { Task { await environment.refreshReminders() } }
            }
            if scheduler.backgroundUnavailable && scheduler.enabled {
                Text("Background refresh is unavailable. Open Sleep to renew reminders.").font(.footnote)
            }
        } footer: { ListCaption {
            if scheduler.access == .unknown {
                Text(scheduler.enabled
                     ? "Nothing can be sent until iOS is asked. Allowing takes one tap, and you can keep using Sleep without it."
                     : "Choose events and tap Save to request notifications. You can keep using Sleep without them.")
            } else if hasChanges {
                Text("Save to apply your changes.")
            } else if scheduler.access == .denied && scheduler.enabled {
                Text("Your choices are saved. Return to Sleep after allowing notifications to update the schedule.")
            }
        } }
    }

    /// Check-ins are the only thing that can tell the app which body clock is yours, so this
    /// section says what they are for rather than treating them as another reminder.
    @ViewBuilder private var checkIns: some View {
        Section {
            Toggle("Ask how alert I feel", isOn: Binding(
                get: { draft.checkInsPerDay > 0 },
                set: { on in
                    draft.checkInsPerDay = on ? DisplayConventions.defaultCheckInsPerDay : 0
                    save()
                }))
            .accessibilityIdentifier("checkins-on")
            if draft.checkInsPerDay > 0 {
                Stepper("\(draft.checkInsPerDay) a day",
                        value: Binding(get: { draft.checkInsPerDay }, set: { draft.checkInsPerDay = $0; save() }),
                        in: 1...CheckInPlan.maximumPerDay)
            }
        } header: { ListCaption { Text("Check-ins") } }
        footer: { ListCaption {
            Text("Tapping the prompt opens the rating straight away. The times are picked for the hours where your predicted energy is least certain, so a rating tells us most. Missing some is fine: nothing is counted against you and the app never nags.")
        } }
    }

    private func eventToggle(_ kind: EnergyEvent.Kind) -> some View {
        Toggle(kind.reminderName, isOn: Binding(
            get: { draft.enabled.contains(kind) },
            set: { enabled in
                if enabled { draft.enabled.insert(kind) }
                else { draft.enabled.remove(kind) }
            }
        )).accessibilityIdentifier("remind-" + kind.rawValue)
    }

    private var quietHours: some View {
        Section {
            Toggle("Extra quiet hours", isOn: Binding(
                get: { draft.quietHours != nil },
                set: { enabled in
                    draft.quietHours = enabled ? .init(start: DisplayConventions.defaultHabitualOnset,
                                                       end: DisplayConventions.defaultHabitualWake) : nil
                }
            )).accessibilityIdentifier("quiet-hours")
            if let hours = draft.quietHours {
                LocalTimePicker(title: "From", time: Binding(
                    get: { draft.quietHours?.start ?? hours.start },
                    set: { draft.quietHours = .init(start: $0, end: draft.quietHours?.end ?? hours.end) }
                ))
                LocalTimePicker(title: "Until", time: Binding(
                    get: { draft.quietHours?.end ?? hours.end },
                    set: { draft.quietHours = .init(start: draft.quietHours?.start ?? hours.start, end: $0) }
                ))
            }
        } footer: { ListCaption {
            if let hours = draft.quietHours, hours.start == hours.end {
                Text("Matching start and end times silence the entire day.")
            } else {
                Text("We skip reminders during your usual and planned sleep hours. Add another quiet period for classes, work or rest.")
            }
        } }
    }

    @ViewBuilder private var upcoming: some View {
        if scheduler.enabled && scheduler.access == .allowed && !scheduler.paused {
            Section {
                if saving {
                    ProgressView("Updating reminders")
                } else if scheduler.upcoming.isEmpty && scheduler.upcomingCheckIns.isEmpty {
                    Text("Nothing scheduled. Check your plan, quiet hours and available sleep history.")
                } else {
                    ForEach(scheduler.upcoming, id: \.self) { event in
                        LabeledContent(event.kind.reminderName, value: Formatting.moment(event.date))
                            .monospacedDigit()
                    }
                    ForEach(scheduler.upcomingCheckIns, id: \.self) { time in
                        LabeledContent("Check-in", value: Formatting.moment(time))
                            .monospacedDigit()
                    }
                }
            } header: { ListCaption { Text("Scheduled · next 48 hours") } }
            footer: { ListCaption {
                Text("Future forecasts can use assumed nights. Open Sleep regularly to refresh these times. Focus and other iOS settings can delay delivery.")
            } }
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await scheduler.save(draft)
                await environment.refreshReminders()
                environment.requestReminderRefresh()
            } catch { problem = error.localizedDescription }
        }
    }
}

#Preview("Off") { NavigationStack { ReminderSettingsView(environment: .preview(.empty)) } }
#Preview("Permission denied") {
    let center = MemoryReminderCenter()
    let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(),
                             reminders: NotificationScheduler(center: center))
    NavigationStack {
        if env.reminders.enabled {
            ReminderSettingsView(environment: env)
        } else {
            ProgressView().task {
                center.decision = .denied
                try? await env.reminders.save(.init(enabled: [.windDown]))
            }
        }
    }
}
#Preview("Scheduled") {
    let env = AppEnvironment.preview()
    NavigationStack {
        if env.reminders.enabled {
            ReminderSettingsView(environment: env)
        } else {
            ProgressView().task { try? await env.reminders.save(.init(enabled: [.windDown, .dailyPeak])) }
        }
    }
}
