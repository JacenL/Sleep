import SleepScience
import SwiftUI

/// Quick entry on Energy and Sleep. It works with no history and no permissions.
struct JournalBar: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.dynamicTypeSize) private var type
    @State private var draft: NapDraft?
    @State private var receipt: Receipt?
    @State private var problem: String?
    @State private var startsRest = false

    private struct Receipt: Equatable {
        let id = UUID()
        var text: String
        /// The activity an Undo removes. An edited one has a new id, so Undo can't reach it.
        var activity: UUID?
        /// The nap to open from here.
        var nap: NapReceipt?
    }

    var body: some View {
        Card(padding: Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    Menu {
                        Button("Log a nap", systemImage: "square.and.pencil") { draft = NapDraft(now: .shownNow) }
                        Button("Start a nap", systemImage: "play") { startsRest = true }.disabled(isResting)
                    } label: { label("Nap", "powersleep") }
                    Menu {
                        ForEach(DayEventKind.allCases, id: \.self) { kind in
                            Button(kind.title, systemImage: kind.symbol) { log(kind) }
                        }
                    } label: { label("Log", "plus.circle") }
                        .accessibilityLabel("Log activity")
                    NavigationLink { DayLog(environment: dashboard.environment) } label: { label("Day log", "list.bullet") }
                }
                .font(.subheadline.weight(.medium))
                if let rest = rests.current {
                    RestStatus(rests: rests, rest: rest) { draft = NapDraft(after: $0, now: .shownNow) }
                }
                if let receipt { confirmation(receipt) }
            }
        }
        .sheet(item: $draft) { draft in
            NapEditor(draft: draft) { saved in show(Receipt(text: describe(saved), nap: saved)) }
        }
        .sheet(isPresented: $startsRest) { RestEditor() }
        .alert("Couldn’t save", isPresented: .constant(problem != nil)) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private var rests: RestKeeper { dashboard.environment.rests }
    private var isResting: Bool { rests.isStarting || rests.current?.isRunning(at: .shownNow) == true }

    private func label(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }

    private func confirmation(_ receipt: Receipt) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(receipt.text).foregroundStyle(Palette.secondaryText).accessibilityIdentifier("journal-receipt")
            Spacer(minLength: Spacing.s)
            if let id = receipt.activity {
                Button("Undo") { undo(id) }.frame(minWidth: 44, minHeight: 44).fontWeight(.medium)
            }
            if let nap = receipt.nap {
                NavigationLink { destination(nap) } label: {
                    Text("View").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .fontWeight(.medium).accessibilityLabel("View this nap")
            }
        }
        .font(.footnote)
        .padding(.horizontal, Spacing.m).padding(.bottom, Spacing.xs)
        .task(id: receipt.id) {
            do { try await Task.sleep(for: .seconds(12)); self.receipt = nil } catch {}
        }
    }

    /// A note is in Day log on its own date. A nap with a time is ordinary sleep, on the day it ended.
    @ViewBuilder private func destination(_ nap: NapReceipt) -> some View {
        switch nap {
        case .note(let day): DayLog(environment: dashboard.environment, day: day.date(in: .current) ?? .shownNow)
        case .sleep(let span):
            DayDetailView(model: DayDetailModel(record: SleepDay(day: Calendar.current.startOfDay(for: span.end)), environment: dashboard.environment))
        }
    }

    private func log(_ kind: DayEventKind) {
        do {
            let id = try dashboard.environment.logEvent(kind, at: .shownNow, now: .shownNow)
            show(Receipt(text: kind.title + " saved in Day log.", activity: id))
        } catch { problem = error.localizedDescription }
    }

    private func undo(_ id: UUID) {
        do {
            try dashboard.environment.deleteNote(id)
            show(Receipt(text: "Removed."))
        } catch {
            receipt = nil
            problem = error.localizedDescription
        }
    }

    private func show(_ next: Receipt) {
        receipt = next
        UIAccessibility.post(notification: .announcement, argument: next.text)
    }

    private func describe(_ saved: NapReceipt) -> String {
        switch saved {
        case .note: return "Nap saved in Day log. Add a wake time there to include it in your sleep log."
        case .sleep(let span):
            let day = Calendar.current.startOfDay(for: span.end)
            let known = dashboard.snapshot?.days.first { $0.day == day }?.hasNightData == true
            let filled = dashboard.snapshot?.ledger.entries.first { $0.day == day }?.filledFromUsualNight == true
            return "Nap added to your sleep log."
                + (known ? "" : filled ? " Its night is unknown, so debt assumes your usual one."
                    : " Debt skips this date until its night is known.")
        }
    }
}

struct DayLog: View {
    @Environment(\.scenePhase) private var phase
    @State private var model: DayLogModel
    @State private var reads = 0
    @State private var draft: NapDraft?
    @State private var activity: ActivityDraft?
    @State private var removing: DayLogModel.Note?

    init(environment: AppEnvironment, day: Date = .shownNow) {
        _model = State(initialValue: DayLogModel(environment: environment, day: day, now: .shownNow))
    }

    /// One read at a time, cancelled when the date changes or the screen goes away.
    private struct Reading: Equatable {
        let key: NightKey
        let count: Int
        let isActive: Bool
    }

    var body: some View {
        CozyList {
            Section { DayStepper(model: model) }
            timeline
            if !model.notes.isEmpty { untimed }
            if model.isToday(now: .shownNow) {
                Section {
                    NavigationLink {
                        AlertnessCheckView(model: AlertnessChecks(environment: model.environment))
                    } label: { Label("Check in now", systemImage: "sun.max") }
                }
            }
            WorkoutToggle(workouts: model.workouts)
        }
        .navigationTitle("Day log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu("Add", systemImage: "plus") {
                Button("Nap", systemImage: "powersleep") { draft = NapDraft(day: model.day, now: .shownNow) }
                Button("Activity", systemImage: "fork.knife") { activity = ActivityDraft(day: model.day, now: .shownNow) }
            }
        }
        .sheet(item: $draft) { NapEditor(draft: $0) }
        .sheet(item: $activity) { ActivityEditor(draft: $0, environment: model.environment) }
        .confirmationDialog("Remove this entry?", isPresented: .constant(removing != nil), titleVisibility: .visible, presenting: removing) { note in
            Button("Remove", role: .destructive) { remove(note) }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: { _ in Text("What was saved can’t be read any more.") }
        .alert("Something went wrong", isPresented: .constant(model.error != nil)) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .task(id: Reading(key: model.key, count: reads, isActive: phase == .active)) {
            guard phase == .active else { return }
            model.dayChanged(now: .shownNow)
            await model.load(now: .shownNow)
        }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { _ in reads += 1 }
        .onReceive(NotificationCenter.default.publisher(for: .dayLogChanged)) { _ in reads += 1 }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in reads += 1 }
        .onChange(of: model.workouts.enabled) { _, enabled in if enabled { reads += 1 } }
        .onDisappear { model.workouts.leave() }
    }

    @ViewBuilder private var timeline: some View {
        let rows = model.rows
        // A day with only untimed notes needs no empty section above them.
        if !rows.isEmpty || model.notes.isEmpty || model.incomplete {
            Section {
                if !model.hasLoaded && rows.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                } else if rows.isEmpty && model.notes.isEmpty && !model.incomplete {
                    VStack(alignment: .leading, spacing: Spacing.xs) {
                        Text("Nothing logged for this day").font(.headline)
                        Text("Add a nap, meal, caffeine or exercise with +.").font(.subheadline).foregroundStyle(Palette.secondaryText)
                    }.padding(.vertical, Spacing.xs)
                }
                ForEach(rows, content: entry)
                if model.incomplete {
                    Button("Some sleep couldn’t be read. Try again") { reads += 1 }
                }
            } footer: {
                if !rows.isEmpty { Text("Activities don’t change the prediction. Things logged close together may be unrelated.") }
            }
        }
    }

    @ViewBuilder private func entry(_ row: DayLogModel.Row) -> some View {
        switch row.kind {
        case .activity(let id, let kind):
            Button { activity = ActivityDraft(editing: id, kind: kind, time: row.time) } label: { DayRow(row: row) }
                .foregroundStyle(.primary).accessibilityHint("Edit or delete")
        case .nap:
            NavigationLink {
                DayDetailView(model: DayDetailModel(record: SleepDay(day: model.day), environment: model.environment))
            } label: { DayRow(row: row) }
                .accessibilityHint("Shows this day’s sleep")
        case .checkIn:
            NavigationLink { AlertnessHistoryView(model: AlertnessChecks(environment: model.environment)) } label: { DayRow(row: row) }
                .accessibilityHint("Shows your check-in history")
        case .workout: DayRow(row: row)
        }
    }

    private var untimed: some View {
        Section("Time unknown") {
            ForEach(model.notes) { note in
                Button {
                    if let minutes = note.minutes { draft = NapDraft(editing: note.id, minutes: minutes, day: note.day, now: .shownNow) }
                    else { removing = note }
                } label: {
                    HStack(spacing: Spacing.m) {
                        IconBadge(systemName: note.minutes == nil ? "questionmark" : "powersleep")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.minutes.map { "Nap · " + Formatting.duration(Double($0) * 60) } ?? "Unreadable entry")
                            Text(note.minutes == nil ? "Remove" : "Add wake time").font(.footnote).foregroundStyle(Palette.accent)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }.foregroundStyle(.primary)
            }
        }
    }

    private func remove(_ note: DayLogModel.Note) {
        removing = nil
        do { try model.environment.deleteNote(note.id) } catch { model.error = error.localizedDescription }
    }
}

private struct DayStepper: View {
    let model: DayLogModel

    var body: some View {
        VStack(spacing: Spacing.s) {
            HStack {
                step("Previous day", "chevron.left", -1)
                Spacer()
                DatePicker("Day", selection: Binding(get: { model.day }, set: { model.show($0, now: .shownNow) }), in: ...Date.shownNow, displayedComponents: .date)
                    .labelsHidden().fixedSize()
                Spacer()
                step("Next day", "chevron.right", 1)
                    .disabled(model.isToday(now: .shownNow))
            }
            if !model.isToday(now: .shownNow) { Button("Back to today") { model.show(.shownNow, now: .shownNow) }.frame(minHeight: 44) }
        }.buttonStyle(.borderless)
    }

    private func step(_ title: String, _ symbol: String, _ days: Int) -> some View {
        Button { model.move(days, now: .shownNow) } label: {
            // The size goes inside the button, or only the arrow itself can be tapped.
            Label(title, systemImage: symbol).labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(Rectangle())
        }
    }
}

private struct DayRow: View {
    @Environment(\.dynamicTypeSize) private var type
    let row: DayLogModel.Row

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            IconBadge(systemName: row.symbol, tint: row.kind == .nap ? Palette.sleep : Palette.accent)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                    if let detail = row.detail { Text(detail).font(.footnote).foregroundStyle(Palette.secondaryText) }
                }
                if !type.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                // Stacked under a nap's own times, this would only repeat the second one.
                if !type.isAccessibilitySize || (row.kind != .nap && row.kind != .workout) {
                    Text(Formatting.time(row.time)).monospacedDigit().foregroundStyle(Palette.secondaryText)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct WorkoutToggle: View {
    let workouts: WorkoutLog

    var body: some View {
        if workouts.available {
            Section {
                Toggle("Show workouts from Health", isOn: Binding(get: { workouts.enabled }, set: { on in
                    if on { Task { await workouts.enable() } } else { workouts.disable() }
                })).disabled(workouts.requesting)
            } footer: {
                if let problem = workouts.problem {
                    Text(problem)
                } else if workouts.foundNothing {
                    Text("No workouts available for this day. You can log exercise by hand.")
                } else {
                    Text("Shows finished workouts while this page is open. They aren’t copied into Day log or its export.")
                }
            }
        }
    }
}

struct ActivityDraft: Identifiable {
    let id = UUID()
    var record: UUID?
    var kind = DayEventKind.meal
    /// Nil until chosen, for a day whose time the app can't know.
    var time: Date?
    let suggestion: Date

    init(day: Date, now: Date = .now, calendar: Calendar = .current) {
        if calendar.isDate(day, inSameDayAs: now) {
            time = now
            suggestion = now
        } else {
            suggestion = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
        }
    }

    init(editing record: UUID, kind: DayEventKind, time: Date) {
        self.record = record
        self.kind = kind
        self.time = time
        suggestion = time
    }
}

private struct ActivityEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: ActivityDraft
    let environment: AppEnvironment
    @State private var problem: String?
    @State private var deleting = false

    var body: some View {
        NavigationStack {
            CozyList {
                Section {
                    Picker("Activity", selection: $draft.kind) {
                        ForEach(DayEventKind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    ChosenTimePicker(title: "When", choice: $draft.time, suggestion: draft.suggestion)
                } footer: {
                    Text(draft.time == nil ? "Choose the time to save this." : "Meal size is relative to your usual meal. Choose Meal to skip the size.")
                }
                if let id = draft.record {
                    Button("Delete activity", role: .destructive) { deleting = true }
                        .confirmationDialog("Delete this activity?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { perform { try environment.deleteNote(id) } }
                        }
                }
            }
            .navigationTitle(draft.record == nil ? "Add activity" : "Edit activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let time = draft.time { perform { try environment.logEvent(draft.kind, at: time, replacing: draft.record, now: .shownNow) } }
                    }.disabled(draft.time == nil)
                }
            }
            .alert("Couldn’t save", isPresented: .constant(problem != nil)) {
                Button("OK") { problem = nil }
            } message: { Text(problem ?? "") }
        }
    }

    private func perform(_ change: () throws -> Void) {
        do { try change(); dismiss() } catch { problem = error.localizedDescription }
    }
}

/// A date and time the user has to choose. It opens on a starting point, which doesn't count as an answer.
struct ChosenTimePicker: View {
    let title: String
    @Binding var choice: Date?
    let suggestion: Date

    var body: some View {
        DatePicker(title, selection: Binding(get: { choice ?? suggestion }, set: { choice = $0 }), in: ...Date.shownNow)
    }
}

#if DEBUG
#Preview("Typical") {
    let env = AppEnvironment.previewWithCheckIns()
    let _ = try? env.logEvent(.lightMeal)
    NavigationStack { DayLog(environment: env) }.environment(Dashboard(environment: env))
}
#Preview("Empty") {
    let env = AppEnvironment.preview(.empty)
    NavigationStack { DayLog(environment: env) }.environment(Dashboard(environment: env))
}
#Preview("No Health") {
    let source = MemoryWorkouts()
    source.available = false
    let env = AppEnvironment(container: Persistence.inMemory(), healthKit: nil, motion: FakeMotionHistoryProvider(),
                             workouts: WorkoutLog(source: source))
    return NavigationStack { DayLog(environment: env) }.environment(Dashboard(environment: env))
}
#endif
