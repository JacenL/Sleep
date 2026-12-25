import SleepScience
import SwiftUI

/// What the quick row does, held in one place so it behaves the same from every tab.
@MainActor @Observable
final class Journal {
    enum Sheet: Identifiable {
        case nap(NapDraft), rest, caffeine, edit(ActivityDraft), log(Date), day(Date)
        var id: String {
            switch self {
            case .nap(let draft): "nap-" + draft.id.uuidString
            case .caffeine: "caffeine"
            case .edit(let draft): draft.id.uuidString
            case .rest: "rest"
            case .log(let day): "log-\(day.timeIntervalSinceReferenceDate)"
            case .day(let day): "day-\(day.timeIntervalSinceReferenceDate)"
            }
        }
    }

    struct Receipt: Equatable {
        let id = UUID()
        var text: String
        /// The activity an Undo removes. An edited one has a new id, so Undo can't reach it.
        struct Activity: Equatable {
            let id: UUID
            let kind: DayEventKind
            let time: Date
        }
        var activity: Activity?
        /// The nap to open from here.
        var nap: NapReceipt?
        var isBrief: Bool { activity == nil && nap == nil }
    }

    let environment: AppEnvironment
    var sheet: Sheet?
    var problem: String?
    private(set) var receipt: Receipt?
    /// Whether one of the three tab screens itself is showing, rather than a page opened from it.
    private(set) var isOnTab = true
    private var tabs: Set<String> = []

    init(environment: AppEnvironment) { self.environment = environment }

    var rests: RestKeeper { environment.rests }
    var isResting: Bool { rests.isStarting || rests.current?.isRunning(at: .shownNow) == true }

    /// Switching tabs hides one and shows another in either order, so count them rather than keep one flag.
    func tab(_ name: String, isShowing: Bool) {
        if isShowing { tabs.insert(name) } else { tabs.remove(name) }
        if isOnTab == tabs.isEmpty { isOnTab.toggle() }
    }

    func log(_ kind: DayEventKind) {
        do {
            let time = Date.shownNow
            let id = try environment.logEvent(kind, at: time, now: time)
            show(Receipt(text: kind.title + " saved in Day log.", activity: .init(id: id, kind: kind, time: time)))
        } catch { problem = error.localizedDescription }
    }

    func undo(_ id: UUID) {
        do {
            try environment.deleteNote(id)
            show(Receipt(text: "Removed."))
        } catch {
            receipt = nil
            problem = error.localizedDescription
        }
    }

    func saved(_ nap: NapReceipt, given data: Dashboard.Snapshot?) {
        show(Receipt(text: Self.describe(nap, given: data), nap: nap))
    }

    /// A note is in Day log on its own date. A nap with a time is ordinary sleep, on the day it ended.
    func open(_ nap: NapReceipt) {
        switch nap {
        case .note(let day): sheet = .log(day.date(in: .current) ?? .shownNow)
        case .sleep(let span): sheet = .day(Calendar.current.startOfDay(for: span.end))
        }
    }

    func clear(_ id: UUID) { if receipt?.id == id { receipt = nil } }

    private func show(_ next: Receipt) {
        receipt = next
        UIAccessibility.post(notification: .announcement, argument: next.text)
    }

    private static func describe(_ saved: NapReceipt, given data: Dashboard.Snapshot?) -> String {
        switch saved {
        case .note: return "Nap saved in Day log. Add a wake time there to include it in your sleep log."
        case .sleep(let span):
            let day = Calendar.current.startOfDay(for: span.end)
            let known = data?.days.first { $0.day == day }?.hasNightData == true
            let filled = data?.ledger.entries.first { $0.day == day }?.filledFromUsualNight == true
            return "Nap added to your sleep log."
                + (known ? "" : filled ? " Its night is unknown, so debt assumes your usual one."
                    : " Debt skips this date until its night is known.")
        }
    }
}

/// Nap, Log and Day log, one tap away on every tab. It works with no history and no permissions.
struct QuickRow: View {
    @Environment(Dashboard.self) private var dashboard
    var stacked = false

    var body: some View {
        let journal = dashboard.journal
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            Menu {
                Button("Log a nap", systemImage: "square.and.pencil") { journal.sheet = .nap(NapDraft(now: .shownNow)) }
                Button("Start a nap", systemImage: "play") { journal.sheet = .rest }.disabled(journal.isResting)
            } label: { word("Nap") }
            divider
            Menu {
                Section {
                    Button("Caffeine", systemImage: "cup.and.saucer") { journal.log(.caffeine) }
                    Button("Caffeine with amount…", systemImage: "plus.circle") { journal.sheet = .caffeine }
                }
                Section {
                    ForEach([DayEventKind.meal, .lightMeal, .usualMeal, .largeMeal], id: \.self) { kind in
                        Button(kind.title, systemImage: kind.symbol) { journal.log(kind) }
                    }
                }
                Button("Exercise", systemImage: "figure.run") { journal.log(.exercise) }
                Menu("More", systemImage: "ellipsis.circle") {
                    ForEach(DayEventKind.context, id: \.self) { kind in
                        Button(kind.title, systemImage: kind.symbol) { journal.log(kind) }
                    }
                }
            } label: { word("Log") }
                .accessibilityLabel("Log activity")
            divider
            Button { journal.sheet = .log(.shownNow) } label: { word("Day log") }
        }
        .buttonStyle(.plain)
        .tint(Color.primary)
    }

    private func word(_ text: String) -> some View {
        Text(text).font(.callout.weight(.semibold)).foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: stacked ? .leading : .center).contentShape(Rectangle())
    }

    @ViewBuilder private var divider: some View {
        if !stacked { Rectangle().fill(Palette.secondaryText.opacity(0.4)).frame(width: 1, height: 18).accessibilityHidden(true) }
    }
}

/// What was just saved, with a way back, and a rest while it lasts. It sits on the page just above the quick row.
struct JournalNotice: View {
    @Environment(Dashboard.self) private var dashboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let journal = dashboard.journal
        VStack(spacing: 0) {
            if let rest = journal.rests.current {
                RestStatus(rests: journal.rests, rest: rest) { journal.sheet = .nap(NapDraft(after: $0, now: .shownNow)) }
                    .padding(.vertical, Spacing.xs)
            }
            if let receipt = journal.receipt {
                confirmation(receipt, journal)
                    .id(receipt.id)
                    .transition(reduceMotion ? .opacity : .push(from: .bottom))
            }
        }
        .padding(.horizontal, Spacing.screenMargin)
        .frame(maxWidth: .infinity)
        .background { if journal.rests.current != nil || journal.receipt != nil { Palette.surface } }
        .animation(.snappy(duration: 0.28), value: journal.receipt)
        .animation(.snappy(duration: 0.28), value: journal.rests.current)
    }

    private func confirmation(_ receipt: Journal.Receipt, _ journal: Journal) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            Text(receipt.text).accessibilityIdentifier("journal-receipt")
            if !type.isAccessibilitySize { Spacer(minLength: Spacing.s) }
            if let item = receipt.activity {
                HStack(spacing: Spacing.m) {
                    Button("Edit") {
                        journal.clear(receipt.id)
                        journal.sheet = .edit(ActivityDraft(editing: item.id, kind: item.kind, time: item.time))
                    }
                    .frame(minWidth: 44, minHeight: 44).fontWeight(.semibold)
                    Button("Undo") { journal.undo(item.id) }.frame(minWidth: 44, minHeight: 44).fontWeight(.semibold)
                }
            }
            if let nap = receipt.nap {
                Button("View") { journal.open(nap) }.frame(minWidth: 44, minHeight: 44).fontWeight(.semibold)
                    .accessibilityLabel("View this nap")
            }
        }
        .font(.subheadline)
        .frame(minHeight: 52)
        .task(id: receipt.id) {
            do { try await Task.sleep(for: .seconds(receipt.isBrief ? 4 : 12)); journal.clear(receipt.id) } catch {}
        }
    }
}

/// Everything the quick row opens, presented over whichever tab is showing.
struct JournalSheets: ViewModifier {
    @Bindable var journal: Journal
    let dashboard: Dashboard

    func body(content: Content) -> some View {
        content
            .sheet(item: $journal.sheet) { sheet in
                Group {
                    switch sheet {
                    case .nap(let draft): NapEditor(draft: draft) { journal.saved($0, given: dashboard.snapshot) }
                    case .edit(let draft):
                        ActivityEditor(draft: draft, environment: journal.environment)
                    case .caffeine:
                        ActivityEditor(draft: .caffeineNow, environment: journal.environment)
                    case .rest: RestEditor()
                    case .log(let day):
                        NavigationStack {
                            DayLog(environment: journal.environment, day: day).toolbar { close }
                        }
                    case .day(let day):
                        NavigationStack {
                            DayDetailView(model: DayDetailModel(record: SleepDay(day: day), environment: journal.environment)).toolbar { close }
                        }
                    }
                }
                .environment(dashboard)
                .tint(Palette.accent)
            }
            .alert("Couldn’t save", isPresented: .constant(journal.problem != nil)) {
                Button("OK") { journal.problem = nil }
            } message: { Text(journal.problem ?? "") }
    }

    private var close: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Done") { journal.sheet = nil } }
    }
}
