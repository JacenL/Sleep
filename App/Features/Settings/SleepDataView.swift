import SwiftUI

/// The M2 data screen: every source merged by day, and the controls for recording sleep by hand.
/// A plain list on purpose; the designed screens arrive in M3 and M4 and will reuse its view model.
struct SleepDataView: View {
    @State var model: SleepDataViewModel
    @State private var editing: EditorTarget?

    var body: some View {
        List {
            sourcesSection
            trackingSection
            if !model.suggestions.isEmpty { suggestionsSection }
            if !model.needsReview.isEmpty { reviewSection }
            entriesSection
            daysSection
        }
        .navigationTitle("Sleep data")
        .toolbar {
            Button("Add", systemImage: "plus") { editing = .new }
        }
        .sheet(item: $editing) { target in
            EntryEditorView(target: target) { start, end in
                Task {
                    switch target {
                    case .new: await model.save(nil, start: start, end: end)
                    case .entry(let entry): await model.save(entry, start: start, end: end)
                    case .suggestion(let suggestion): await model.adjust(suggestion, start: start, end: end)
                    }
                }
            }
        }
        .alert("Something went wrong", isPresented: .constant(model.errorMessage != nil)) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { _ in
            Task { await model.load() }
        }
    }

    private var sourcesSection: some View {
        Section("Sources") {
            switch model.healthAccess {
            case .unavailable:
                Text("Health is not available on this device.").foregroundStyle(.secondary)
            case .notRequested:
                Button("Read sleep from Health") { Task { await model.requestHealthAccess() } }
            case .requested:
                Text("Health access was asked for. If no Health sleep appears, check Settings › Health › Data Access & Devices › Sleep.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Toggle("Suggest nights from phone motion", isOn: $model.motionSuggestionsEnabled)
            if model.motionSuggestionsEnabled && !model.motionAvailable {
                Text("Motion history is not available on this device.").font(.footnote).foregroundStyle(.secondary)
            } else if model.motionSuggestionsEnabled && model.motionAuthorization == .denied {
                Text("Motion & Fitness access is off for Sleep in Settings.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var trackingSection: some View {
        Section {
            Button(model.openBedtime == nil ? "Going to sleep" : "I'm awake",
                   systemImage: model.openBedtime == nil ? "moon.zzz" : "sun.horizon") {
                Task { await model.toggleTracking() }
            }
            if let bedtime = model.openBedtime {
                Text("Bedtime logged at \(Formatting.time(bedtime))").foregroundStyle(.secondary)
            }
            Toggle("I didn't sleep last night", isOn: Binding(
                get: { model.lastNightMarkedNoSleep },
                set: { marked in Task { await model.setNoSleep(marked, nightEndingOn: model.lastNight) } }))
        } header: {
            Text("Tracking")
        } footer: {
            Text("Without this, a night with nothing recorded is assumed to be a usual night.")
        }
    }

    private var suggestionsSection: some View {
        Section("To confirm") {
            ForEach(model.suggestions) { suggestion in
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Your phone was still \(Formatting.time(suggestion.start)) to \(Formatting.time(suggestion.end)). Is that when you slept?")
                    HStack {
                        Button("Yes") { Task { await model.confirm(suggestion) } }
                        Button("Adjust") { editing = .suggestion(suggestion) }
                        Button("I didn't sleep") { Task { await model.rejectAsNoSleep(suggestion) } }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var reviewSection: some View {
        Section {
            ForEach(model.needsReview) { entry in
                Button { editing = .entry(entry) } label: {
                    EntryRow(entry: entry)
                }
            }
            .onDelete { offsets in delete(offsets, from: model.needsReview) }
        } header: {
            Text("Needs review")
        } footer: {
            Text("A bedtime was logged but no wake-up for a long time. Not counted until you fix the times.")
        }
    }

    private var entriesSection: some View {
        Section("Your entries") {
            if model.entries.isEmpty {
                Text("Nothing logged in the app yet.").foregroundStyle(.secondary)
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
    case entry(SleepEntry)
    case suggestion(MotionSuggestion)

    var id: String {
        switch self {
        case .new: "new"
        case .entry(let entry): entry.id.uuidString
        case .suggestion(let suggestion): "suggestion-\(suggestion.start.timeIntervalSince1970)"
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
                    .font(.footnote).foregroundStyle(.secondary)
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
                    Text("Didn't sleep").foregroundStyle(.secondary)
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
                        Text(episode.originText).foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                }
            }
        }
    }
}

#Preview("Typical data") {
    NavigationStack { SleepDataView(model: SleepDataViewModel(env: .preview(.irregular))) }
}

#Preview("No data") {
    NavigationStack { SleepDataView(model: SleepDataViewModel(env: .preview(.empty))) }
}

#Preview("Permission denied") {
    NavigationStack {
        SleepDataView(model: SleepDataViewModel(env: .preview(.empty), healthAccessOverride: .requested))
    }
}
