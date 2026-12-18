import SwiftUI
import SleepScience

/// The M2 data screen: every source merged by day, and the controls for recording sleep by hand.
/// A plain list on purpose; the designed screens arrive in M3 and M4 and will reuse its view model.
struct SleepDataView: View {
    @State var model: SleepDataViewModel
    @State private var editing: EditorTarget?

    var body: some View {
        CozyList {
            sourcesSection
            trackingSection
            entriesSection
            Section {
                Stepper(value: $model.sleepNeed, in: DisplayConventions.sleepNeedRangeHours, step: 0.25) {
                    LabeledContent("Sleep need", value: Formatting.duration(model.sleepNeed * 3600))
                }
            } footer: {
                Text("Choose your nightly target. This changes the debt calculation and energy forecast. The app can’t measure your individual need.")
            }
            Section {
                ReminderLink(environment: model.env)
                NavigationLink { YourDataView(environment: model.env) } label: {
                    Label("Export or delete data", systemImage: "externaldrive")
                }
            }
            daysSection
        }
        .navigationTitle("Sleep data")
        .toolbar {
            Button("Add", systemImage: "plus") { editing = .new }
        }
        .sheet(item: $editing) { target in
            let entry: SleepEntry? = if case .entry(let entry) = target { entry } else { nil }
            EntryEditorView(target: target, onDelete: entry.map { entry in { Task { await model.delete(entry) } } }) { start, end in
                Task { await model.save(entry, start: start, end: end) }
            }
        }
        .alert("Something went wrong", isPresented: .constant(model.errorMessage != nil)) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { change in
            guard change.object as? SleepDataViewModel !== model else { return }
            Task { await model.load() }
        }
    }

    private var sourcesSection: some View {
        Section {
            SleepSourceControls(model: model)
            Stepper(value: $model.fallAsleepMinutes, in: 0...60, step: 5) {
                LabeledContent("Fall-asleep allowance",
                               value: model.fallAsleepMinutes == 0 ? "None" : "\(model.fallAsleepMinutes) min")
            }
        } header: {
            Text("Sources")
        } footer: {
            Text("Nights are detected from when your phone was still, and are estimated time in bed. The allowance is your own setting, taken off the start of each detected or logged night.")
        }
    }

    private var trackingSection: some View {
        Section {
            Button(model.openBedtime == nil ? "Going to sleep" : "I'm awake",
                   systemImage: model.openBedtime == nil ? "moon.zzz" : "sun.horizon") {
                Task { await model.toggleTracking() }
            }
            if let bedtime = model.openBedtime {
                Text("Bedtime logged at \(Formatting.time(bedtime))").foregroundStyle(Palette.secondaryText)
            }
            Toggle("No sleep last night", isOn: Binding(
                get: { model.lastNightMarkedNoSleep },
                set: { marked in Task { await model.setNoSleep(marked, nightEndingOn: model.lastNight) } }))
        } header: {
            Text("Tracking")
        } footer: {
            Text("Going to sleep is optional. It tells Sleep you were still up until then, for nights when your phone lies still first. You don’t need to tap again when you wake up. A night with nothing recorded or detected is assumed to be a usual night.")
        }
    }

    private var entriesSection: some View {
        Section("Your entries · \(model.entries.count)") {
            if model.entries.isEmpty {
                Text("Nothing logged or detected yet.").foregroundStyle(Palette.secondaryText)
            }
            ForEach(model.entries) { entry in
                Button { editing = .entry(entry) } label: {
                    EntryRow(entry: entry)
                }
                .disabled(entry.status == .open)
            }
            .onDelete { offsets in delete(offsets, from: model.entries) }
        }
    }

    private var daysSection: some View {
        Section("All sources, by day") {
            ForEach(model.days) { day in
                DayRowView(day: day)
            }
        }
    }

    private func delete(_ offsets: IndexSet, from list: [SleepEntry]) {
        let targets = offsets.map { list[$0] }
        Task { for entry in targets { await model.delete(entry) } }
    }
}

enum EditorTarget: Identifiable {
    case new
    /// A new entry ending on this day.
    case night(Date)
    case entry(SleepEntry)

    var id: String {
        switch self {
        case .new: "new"
        case .night(let day): "night-\(day.timeIntervalSince1970)"
        case .entry(let entry): entry.id.uuidString
        }
    }
}

private struct EntryRow: View {
    let entry: SleepEntry

    var body: some View {
        VStack(alignment: .leading) {
            if let end = entry.end {
                Text("\(Formatting.day(entry.start)) \(Formatting.time(entry.start)) – \(Formatting.time(end))")
                Text(Formatting.duration(end.timeIntervalSince(entry.start)) + " · "
                     + SleepDataViewModel.originText([entry.origin]))
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            } else {
                Text("In bed since \(Formatting.day(entry.start)) \(Formatting.time(entry.start))")
            }
        }
        .foregroundStyle(.primary)
    }
}

private struct DayRowView: View {
    let day: SleepDataViewModel.DayRow

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                Text(Formatting.day(day.day)).font(.headline)
                Spacer()
                if day.noSleepMarked {
                    Text(day.noSleepDetected ? "No sleep detected" : "No sleep").foregroundStyle(Palette.secondaryText)
                } else if day.episodes.isEmpty {
                    Text("No data").foregroundStyle(.tertiary)
                } else {
                    Text(Formatting.duration(day.total)).monospacedDigit()
                }
            }
            ForEach(day.episodes) { episode in
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: episode.isNap ? "powersleep" : "moon.fill")
                        .foregroundStyle(Palette.sleep)
                        .accessibilityLabel(episode.isNap ? "Nap" : "Night")
                    VStack(alignment: .leading) {
                        Text((episode.isNap ? "Nap · " : "")
                             + "\(Formatting.time(episode.interval.start)) – \(Formatting.time(episode.interval.end)), \(Formatting.duration(episode.asleep))"
                             + (episode.isEstimated ? " · estimated" : ""))
                        Text(episode.originText).foregroundStyle(Palette.secondaryText)
                    }
                    .font(.footnote)
                }
            }
        }
    }
}

#Preview("Typical data") {
    NavigationStack {
        SleepDataView(model: SleepDataViewModel(env: .preview(
            .empty, motion: .sampleWeek(endingAt: .now, calendar: .current))))
    }
}

#Preview("No data") {
    NavigationStack { SleepDataView(model: SleepDataViewModel(env: .preview(.empty))) }
}

#Preview("Permission denied") {
    NavigationStack {
        SleepDataView(model: SleepDataViewModel(env: .preview(.empty, motion: {
            let denied = FakeMotionHistoryProvider()
            denied.authorization = .denied
            return denied
        }()), healthAccessOverride: .requested))
    }
}

/// Same access controls during setup and later in Sleep data.
struct SleepSourceControls: View {
    let model: SleepDataViewModel

    var body: some View {
        Group {
            motionStatus
            if model.motionAvailable {
                Text("Keep your phone near your bed. Motion and steps help estimate time in bed. Quiet time awake can look like sleep.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            }
            switch model.healthAccess {
            case .unavailable:
                Text("Health is not available on this device.").foregroundStyle(Palette.secondaryText)
            case .notRequested:
                Button("Read sleep from Health") { Task { await model.requestHealthAccess() } }
                Text("Include sleep recorded by a watch or another app. Sleep only asks to read sleep records.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            case .requested:
                Text("Health access was asked for. If no Health sleep appears, check Settings › Health › Data Access & Devices › Sleep.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            }
            if model.requestingAccess { ProgressView("Updating sleep data") }
        }
        .disabled(model.requestingAccess)
    }

    @ViewBuilder private var motionStatus: some View {
        if !model.motionAvailable {
            Text("Phone motion history is not available on this device.").foregroundStyle(Palette.secondaryText)
        } else {
            switch model.motionAuthorization {
            case .denied, .restricted:
                Text("Motion & Fitness is off for Sleep, so nights are not detected. Turn it on in Settings › Privacy & Security › Motion & Fitness.")
                    .foregroundStyle(Palette.secondaryText)
            case .notDetermined:
                Button("Set up Motion & Fitness", systemImage: "iphone.gen3") {
                    Task { await model.requestMotionAccess() }
                }
            case .authorized:
                Label("Automatic tracking is on", systemImage: "checkmark.circle")
                if let run = model.lastDetectionRun {
                    LabeledContent("Detection last ran", value: Formatting.time(run))
                } else {
                    Text("Detection has not run yet.").foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }
}
