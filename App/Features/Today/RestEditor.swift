import SleepScience
import SwiftUI

/// Plans a rest from now. It asks how much time there is, never how much sleep there will be.
struct RestEditor: View {
    private enum Mode: String, CaseIterable {
        case length = "Length"
        case finish = "Finish by"
    }

    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var mode = Mode.length
    @State private var minutes = 0
    @State private var finish: Date?
    @State private var wantsAlarm = false
    @State private var starting: Task<Void, Never>?
    @State private var problem: RestError?
    @State private var failure: String?

    private var rests: RestKeeper { dashboard.environment.rests }

    private var plan: RestPlan? {
        switch mode {
        case .length: minutes > 0 ? .minutes(minutes) : nil
        case .finish: finish.map(RestPlan.until)
        }
    }

    var body: some View {
        NavigationStack {
            // The window starts when Start is tapped, so it moves with the clock until then.
            TimelineView(.everyMinute) { moment in
                form(now: moment.date.previewed)
            }
            .navigationTitle("Start a nap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if starting != nil { ProgressView() } else {
                        Button("Start") { start(alert: wantsAlarm ? .alarm : .none) }.disabled(plan == nil)
                    }
                }
            }
            .disabled(starting != nil)
            .interactiveDismissDisabled(starting != nil)
            .onChange(of: mode) { problem = nil }
            .onChange(of: minutes) { problem = nil }
            .onChange(of: finish) { problem = nil }
            .onChange(of: wantsAlarm) { problem = nil }
            .alert("Couldn’t start", isPresented: .constant(failure != nil)) {
                Button("OK") { failure = nil }
            } message: { Text(failure ?? "") }
        }
    }

    private func form(now: Date) -> some View {
        let window = plan.flatMap { try? $0.window(from: now) }
        return CozyList {
            Section {
                WordPicker(title: "How to say it", options: Mode.allCases, selection: $mode)
                switch mode {
                case .length: MinuteChoice(minutes: $minutes)
                case .finish:
                    DatePicker("Finish by", selection: Binding(get: { finish ?? now }, set: { finish = next($0, after: now) }),
                               displayedComponents: .hourAndMinute)
                }
                if let window {
                    LabeledContent("Rest", value: Formatting.moment(window.start, relativeTo: now) + " – " + Formatting.moment(window.end, relativeTo: now))
                        .accessibilityIdentifier("rest-window")
                }
            } header: { ListCaption { Text("How much time do you have?") } } footer: { ListCaption {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    if plan != nil, window == nil { Text(RestError.length.localizedDescription) }
                    if let window { ForEach(notes(on: window), id: \.self, content: Text.init) }
                    Text("This plans time to rest and records no sleep. You can log how long you slept afterwards. Only the latest rest is kept.")
                }
            } }
            Section {
                Toggle("Wake alarm", isOn: $wantsAlarm)
            } footer: { ListCaption {
                Text(wantsAlarm
                     ? "Rings when the time is up, even in Silent mode or a Focus. It may not ring if you’ve hidden or locked the Sleep app. For anything you can’t miss, set an alarm in Clock too."
                     : "No alarm. Nothing will tell you when the time is up.")
            } }
            if let problem {
                Section {
                    Label(problem.localizedDescription, systemImage: "exclamationmark.circle").foregroundStyle(.primary)
                    if wantsAlarm { Button("Rest without an alarm") { start(alert: .none) }.disabled(plan == nil) }
                    if problem == .alarmsOff, let settings = URL(string: UIApplication.openSettingsURLString) {
                        Link("Open Settings", destination: settings)
                    }
                }
            }
        }
    }

    /// The picker gives a time of day. A rest can end after midnight, so take the next time the clock shows it.
    private func next(_ time: Date, after now: Date) -> Date {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        return Calendar.current.nextDate(after: now, matching: parts, matchingPolicy: .nextTime) ?? time
    }

    private func notes(on window: DateInterval) -> [String] {
        var notes: [String] = []
        if let data = dashboard.snapshot, let forecast = data.forecast,
           let night = data.plan.night(after: forecast, preferences: data.preferences), night.bed < window.end, night.wake > window.start {
            notes.append("This overlaps your planned bedtime, \(Formatting.moment(night.bed)).")
        }
        let rest = SleepEpisode(fragments: [window], quality: .manual, origins: [.typed])
        if !DayAssigner.isNap(rest, in: .current) {
            notes.append("Sleep that ends then counts as part of a night, so log it in Nights instead.")
        }
        return notes
    }

    private func start(alert: Rest.Alert) {
        guard starting == nil, let plan else { return }
        problem = nil
        starting = Task {
            defer { starting = nil }
            do {
                let started = try await rests.start(plan, alert: alert, now: { .shownNow })
                if case .started(let rest) = started {
                    UIAccessibility.post(notification: .announcement, argument: "Rest until " + Formatting.moment(rest.plannedEnd))
                }
                dismiss()
            } catch let error as RestError { problem = error } catch { failure = error.localizedDescription }
        }
    }
}

/// The current rest in the quick row: what it is doing now, and what can be done about it.
struct RestStatus: View {
    @Environment(\.dynamicTypeSize) private var type
    let rests: RestKeeper
    let rest: Rest
    /// Opens the nap form for a finished rest.
    let log: (Rest) -> Void
    @State private var problem: String?

    var body: some View {
        // Ticks land on the planned end, so the row changes over at the right moment.
        TimelineView(.periodic(from: rest.plannedEnd.addingTimeInterval(-DisplayConventions.napMaximumDuration), by: 60)) { moment in
            let now = moment.date.previewed
            let running = rest.isRunning(at: now)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout())
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(running ? "Rest until " + Formatting.moment(rest.plannedEnd, relativeTo: now)
                         : "Planned rest " + Formatting.moment(rest.start, relativeTo: now) + " – " + Formatting.time(rest.end))
                        .font(.subheadline.weight(.medium))
                    if let detail = detail(running: running) {
                        Text(detail).font(.footnote).foregroundStyle(Palette.secondaryText)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("rest-status")
                if !type.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                actions(running: running)
            }
            .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.xs)
        }
        .alert("Something went wrong", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    @ViewBuilder private func actions(running: Bool) -> some View {
        Group {
            if running {
                Button("End rest") { act { try rests.end(rest.id, now: .shownNow) } }.disabled(rests.isStarting)
            } else if rest.mayHaveAlarm {
                Button("Stop alarm") { act { try rests.end(rest.id, now: .shownNow) } }
            } else {
                Button("Log sleep") { log(rest) }
                Button("Dismiss") { act { try rests.dismiss(rest.id, now: .shownNow) } }
            }
        }
        .font(.subheadline.weight(.medium)).buttonStyle(.borderless).frame(minWidth: 44, minHeight: 44)
    }

    private func detail(running: Bool) -> String? {
        if rest.mayHaveAlarm {
            if rests.isUnsure { return "Couldn’t check the alarm. It may still sound." }
            switch rest.alarm {
            case .scheduling: return rests.isStarting ? "Setting the alarm" : "Checking the alarm"
            case .scheduled: return running ? "Alarm set for " + Formatting.time(rest.plannedEnd) : "The alarm may be ringing."
            default: return "The alarm may still sound."
            }
        }
        guard running else { return nil }
        switch rest.alert {
        case .none: return "No alarm"
        case .clock: return "Your Clock timer is managed in Clock"
        case .alarm: return "The alarm is no longer set"
        }
    }

    private func act(_ change: () throws -> Void) {
        do { try change() } catch { problem = error.localizedDescription }
    }
}

#Preview("Typical") {
    RestEditor().environment(Dashboard(environment: .preview()))
}
#Preview("Empty") {
    RestEditor().environment(Dashboard(environment: .preview(.empty)))
}
#Preview("Alarms off") {
    let alarms = MemoryAlarms()
    alarms.access = .denied
    let environment = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(), alarms: alarms)
    return RestEditor().environment(Dashboard(environment: environment))
}
