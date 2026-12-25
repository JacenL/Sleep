import SwiftUI
import SleepScience

/// Everything the app has stored or read, night by night, with controls for adding and correcting it.
struct SleepDataView: View {
    @State var model: SleepDataViewModel
    @State private var editing: EditorTarget?

    var body: some View {
        CozyList {
            entriesSection
            Section {
                Toggle("No sleep last night", isOn: Binding(
                    get: { model.lastNightMarkedNoSleep },
                    set: { marked in Task { await model.setNoSleep(marked, nightEndingOn: model.lastNight) } }))
            } footer: { ListCaption {
                Text("The forecast fills in a night with nothing recorded or detected at your usual times.")
            } }
            daysSection
        }
        .navigationTitle("Sleep log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Add", systemImage: "plus") { editing = .new }
        }
        .sheet(item: $editing) { target in
            let entry: SleepEntry? = if case .entry(let entry) = target { entry } else { nil }
            EntryEditorView(target: target, onDelete: entry.map { entry in { Task { await model.delete(entry) } } }) { start, end in
                Task { await model.save(entry, start: start, end: end) }
            }
        }
        .modifier(KeepsSleepDataFresh(model: model))
    }

    private var entriesSection: some View {
        Section(titled: "Your entries · \(model.entries.count)") {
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
        Section(titled: "All sources, by day") {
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
                let overnight = !Calendar.current.isDate(entry.start, inSameDayAs: end)
                let wake = overnight ? Formatting.day(end) + " " + Formatting.time(end) : Formatting.time(end)
                Text(Formatting.day(entry.start) + " " + Formatting.time(entry.start) + " – " + wake)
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

/// Same access controls during setup and later in Settings.
struct SleepSourceControls: View {
    let model: SleepDataViewModel

    var body: some View {
        Group {
            motionStatus
            if model.motionAvailable {
                Text("Keep your phone nearby. Motion and steps help estimate time in bed. Quiet time awake can look like sleep.")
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
                Text("Missing sleep from Health? Check Settings › Health › Data Access & Devices › Sleep.")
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
                HStack(alignment: .top, spacing: Spacing.m) {
                    RowSymbol("figure.walk.motion", tint: Palette.secondaryText)
                    Text("Motion & Fitness is off for Sleep, so nights are not detected. Turn it on in Settings › Privacy & Security › Motion & Fitness.")
                        .foregroundStyle(Palette.secondaryText)
                }
            case .notDetermined:
                Button("Set up Motion & Fitness", systemImage: "iphone.gen3") {
                    Task { await model.requestMotionAccess() }
                }
            case .authorized:
                HStack(spacing: Spacing.m) {
                    RowSymbol("checkmark.circle.fill", tint: Palette.accent)
                    Text("Automatic tracking is on")
                }
                if let run = model.lastDetectionRun {
                    LabeledContent("Detection last ran", value: Formatting.time(run))
                } else {
                    Text("Detection has not run yet.").foregroundStyle(Palette.secondaryText)
                }
            }
        }
    }
}
