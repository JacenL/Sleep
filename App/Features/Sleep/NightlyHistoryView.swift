import Charts
import SleepScience
import SwiftUI

struct NightlyHistoryView: View {
    @State var model: NightlyHistory
    @State private var export: PreparedNights?
    @State private var preparing = false
    @State private var editingRange = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                rangeControl
                if let report = currentReport {
                    if report.incomplete {
                        Card(padding: Spacing.m, tint: Palette.energyHigh) {
                            HStack(spacing: Spacing.m) {
                                IconBadge(systemName: "exclamationmark.circle", tint: Palette.energyHigh)
                                Text("A sleep source couldn’t be read. This report is partial.")
                                    .font(.callout)
                                Spacer()
                                Button("Try again") { Task { await model.load() } }
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                    if report.hasRecords {
                        NightlyOverview(report: report)
                    } else {
                        ContentUnavailableView("No nights recorded", systemImage: "moon.zzz",
                            description: Text("Choose another range or tap a date below to log sleep."))
                    }
                    NightRows(nights: report.nights, calendar: model.calendar)
                } else {
                    ProgressView("Reading sleep history").padding(.top, 60)
                }
            }
            .padding(.horizontal, Spacing.screenMargin).padding(.bottom, 40)
        }
        .background(Palette.background)
        .navigationTitle("Sleep history")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Export", systemImage: "square.and.arrow.up") { prepare() }
                .disabled(model.loading || preparing || currentReport?.hasRecords != true)
                .accessibilityIdentifier("export-nights")
        }
        .task(id: model.period) { await model.load() }
        .onChange(of: phase) { _, state in
            if state == .active && export == nil { Task { await model.load() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .sleepDataChanged)) { _ in
            Task { await model.load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Task { await model.load() }
        }
        .refreshable { await model.load() }
        .sheet(isPresented: $editingRange) {
            HistoryDates(start: model.from, end: model.through) { start, end in
                model.from = start
                model.through = end
                if model.period == .custom { Task { await model.load() } }
                else { model.period = .custom }
            }
        }
        .sheet(item: $export) { ExportNights(export: $0) }
    }

    private var rangeControl: some View {
        VStack(spacing: 4) {
            let values = NightlyHistory.Period.allCases
            let selected = Binding(get: { model.period }, set: { (next: NightlyHistory.Period) in
                if next == .custom { editingRange = true } else { model.period = next }
            })
            SegmentedPillPicker(title: "Time range", options: values, selection: selected)
            Button { editingRange = true } label: {
                let r = model.range(now: .now)
                HStack(spacing: 6) {
                    if r.lowerBound == r.upperBound {
                        Text(r.lowerBound, format: .dateTime.month(.abbreviated).day().year())
                    } else {
                        Text(r.lowerBound..<r.upperBound, format: .interval.day().month(.abbreviated).year())
                    }
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Palette.surface, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(scheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x171E34).opacity(0.06), lineWidth: 0.5)
                }
                .frame(minHeight: 44)
            }.accessibilityHint("Choose a custom date range")
        }.padding(.top, 10)
    }

    // Keep scroll position when revisiting the same dates after editing.
    // Never show or export an older range under a new date label.
    private var currentReport: NightlyReport? {
        let range = model.range(now: .now)
        guard let report = model.report, report.nights.first?.id == range.lowerBound,
              report.nights.last?.id == range.upperBound else { return nil }
        return report
    }

    private func prepare() {
        guard let report = currentReport, let first = report.nights.first, let last = report.nights.last,
              !model.loading else { return }
        let revision = model.revision
        preparing = true
        Task {
            let (simple, full) = await Task.detached(priority: .userInitiated) { (report.spreadsheet(), report.csv()) }.value
            if revision == model.revision, currentReport != nil {
                export = PreparedNights(simple: simple, full: full, start: first.id, end: last.id, partial: report.incomplete)
            }
            preparing = false
        }
    }
}

private struct HistoryDates: View {
    @Environment(\.dismiss) private var dismiss
    @State var start: Date
    @State var end: Date
    let apply: (Date, Date) -> Void

    var body: some View {
        NavigationStack {
            CozyList {
                Section {
                    DatePicker("From", selection: $start, in: ...end, displayedComponents: .date)
                    DatePicker("Through", selection: $end, in: start...Date.now, displayedComponents: .date)
                } footer: { Text("Both dates are included. Each night belongs to the day you woke up.") }
            }
            .navigationTitle("Choose dates").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Apply") { apply(start, end); dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct NightlyOverview: View {
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    let report: NightlyReport

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle("Average night")
                if let average = report.average { DurationText(average, size: 44) } else { Text("—").font(Typography.largeNumeral) }
                Text("\(report.count) of \(report.nights.count) nights" + (report.estimatedCount == 0 ? "" : report.estimatedCount == report.count ? " · all estimated" : " · \(report.estimatedCount) estimated"))
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                Group {
                    switch report.grouping {
                    case .night: NightBars(nights: report.nights)
                    case .week: GroupBars(groups: report.groups(by: .weekOfYear), unit: .weekOfYear)
                    case .month: GroupBars(groups: report.groups(by: .month), unit: .month)
                    }
                }
                .id(report.nights.first?.id).padding(.vertical, Spacing.m)
                if let longest = report.longest, let shortest = report.shortest, longest.id != shortest.id {
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.s))
                    layout {
                        extreme("Longest", longest)
                        extreme("Shortest", shortest)
                    }
                }
                Text(caption).font(.caption).foregroundStyle(Palette.secondaryText).padding(.top, Spacing.s)
            }
        }
    }

    private var caption: String {
        let bars = switch report.grouping {
        case .night: report.estimatedCount > 0 && report.estimatedCount < report.count ? "Striped bars are estimates. " : ""
        case .week: "Each bar is the average night in that week. "
        case .month: "Each bar is the average night in that month. "
        }
        return bars + "Missing nights are left out, and naps are counted separately."
    }

    private func extreme(_ title: String, _ night: NightSummary) -> some View {
        DayLink(day: night.day) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.medium)).foregroundStyle(Palette.secondaryText)
                Text(Formatting.duration(night.duration ?? 0)).font(Typography.rowNumeral)
                Text(Formatting.day(night.id)).font(.caption).foregroundStyle(Palette.secondaryText)
            }
            .padding(Spacing.m).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.inset, in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(scheme == .dark ? Color.white.opacity(0.06) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle()).foregroundStyle(Color.primary)
    }
}

/// Averages by week or month. Tap one for its dates and how many nights it holds.
private struct GroupBars: View {
    @Environment(\.colorScheme) private var scheme
    let groups: [NightlyReport.Group]
    let unit: Calendar.Component
    @State private var selection: Date?

    private var selected: NightlyReport.Group? {
        selection.flatMap { date in groups.first { $0.interval.contains(date) && date < $0.interval.end } }
    }

    var body: some View {
        let most = max(4, ((groups.compactMap(\.average).max() ?? 0) / 3600 / 2).rounded(.up) * 2)
        Chart {
            ForEach(groups) { group in
                if let average = group.average {
                    BarMark(x: .value("Start", group.interval.start, unit: unit), y: .value("Average hours", average / 3600), width: .ratio(0.62))
                        .cornerRadius(5)
                        .foregroundStyle(LinearGradient(
                            colors: [Palette.sleep, Palette.sleep.opacity(0.75)],
                            startPoint: .top,
                            endPoint: .bottom
                        ))
                        .opacity(selected == nil || selected == group ? 1 : 0.38)
                }
            }
        }
        .chartXScale(domain: (groups.first?.interval.start ?? .now)...(groups.last?.interval.end ?? .now))
        .chartYScale(domain: 0...most)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, most / 2, most]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3])).foregroundStyle(Palette.secondaryText.opacity(0.25))
                if let number = value.as(Double.self) { AxisValueLabel { Text("\(Int(number)) h").foregroundStyle(Palette.secondaryText) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: unit == .month ? .dateTime.month(.abbreviated) : .dateTime.month(.abbreviated).day()).foregroundStyle(Palette.secondaryText)
            }
        }
        .chartXSelection(value: $selection)
        // Axis dates collide at the largest sizes. Selecting a bar prints its date and hours in full size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height: 164)
        .sensoryFeedback(.selection, trigger: selected?.id)
        .accessibilityIdentifier("group-bars")
        if let selected {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(unit == .month ? selected.interval.start.formatted(.dateTime.month(.wide).year()) : "Week of " + Formatting.longDay(selected.interval.start))
                        .font(.subheadline.weight(.semibold))
                    Text("^[\(selected.count) night](inflect: true)").font(.caption).foregroundStyle(Palette.secondaryText)
                }
                Spacer()
                Text(selected.average.map(Formatting.duration) ?? "No nights").font(Typography.rowNumeral)
            }
            .padding(Spacing.m)
            .background(Palette.inset, in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(scheme == .dark ? Color.white.opacity(0.06) : Color(hex: 0x171E34).opacity(0.05), lineWidth: 0.5)
            }
        }
    }
}

/// One slot per wake date, even across a short or long local day.
struct NightBars: View {
    let nights: [NightSummary]
    var includesNaps = false
    @State private var selection: Double?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grown = false
    private var selected: Int? {
        guard let selection, selection.isFinite, !nights.isEmpty else { return nil }
        return min(nights.count - 1, max(0, Int(selection.rounded())))
    }
    private func value(_ night: NightSummary) -> TimeInterval? {
        guard let duration = night.duration else { return nil }
        return includesNaps ? night.day.totalSleep : duration
    }
    private var maximum: Double {
        let most = (nights.compactMap(value).max() ?? 0) / 3600
        return max(4, (most / 2).rounded(.up) * 2)
    }
    var body: some View {
        let maxHours: Double = maximum
        let width = min(30, nights.count)
        let every = max(1, (width + 3) / 4)
        let offset = nights.count > width ? (nights.count - width + 3) % every : 0
        let ticks: [Double] = Swift.stride(from: offset, to: nights.count, by: every).map { Double($0) }
        bars
        .chartYScale(domain: 0...maxHours)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0.0, maxHours / 2, maxHours]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3])).foregroundStyle(Palette.secondaryText.opacity(0.25))
                if let number = value.as(Double.self) {
                    AxisValueLabel { Text("\(Int(number)) h").foregroundStyle(Palette.secondaryText) }
                }
            }
        }
        .chartXScale(domain: -0.5...(Double(nights.count) - 0.5))
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                if let label = value.as(Double.self), nights.indices.contains(Int(label)) {
                    let index = Int(label)
                    AxisValueLabel(centered: false, anchor: tickAnchor(index)) {
                        Text(nights[index].id, format: .dateTime.month(.abbreviated).day())
                            .font(.caption2).foregroundStyle(Palette.secondaryText)
                    }
                }
            }
        }
        .chartScrollableAxes(nights.count > 30 ? .horizontal : [])
        .chartXVisibleDomain(length: Double(max(width, 1)))
        .chartScrollPosition(initialX: Double(nights.count - width) - 0.5)
        .chartXSelection(value: $selection)
        // Axis dates collide at the largest sizes. Selecting a bar prints its date and hours in full size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { tap in
                // Keep the selected date after lift so its day link is reachable.
                proxy.selectXValue(at: tap.location.x)
            }
        }
        .frame(height: 164)
        .sensoryFeedback(.selection, trigger: selected)
        .onAppear { withAnimation(reduceMotion ? nil : .smooth(duration: 0.7)) { grown = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(includesNaps ? "Daily sleep including naps" : "Overnight sleep by wake date")
        .accessibilityValue(spokenSelection)
        .accessibilityAdjustableAction { direction in
            guard !nights.isEmpty else { return }
            let index = selected ?? nights.count - 1
            switch direction {
            case .increment: selection = Double(min(nights.count - 1, index + 1))
            case .decrement: selection = Double(max(0, index - 1))
            @unknown default: break
            }
        }
        .accessibilityIdentifier("night-bars")
        if let selected {
            let night = nights[selected]
            HStack(spacing: 8) {
                DayLink(day: night.day) {
                    HStack(spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Formatting.day(night.id)).font(.subheadline.weight(.semibold))
                            Text(night.status).font(.caption).foregroundStyle(Palette.secondaryText)
                        }
                        Spacer(minLength: 2)
                        Text(value(night).map(Formatting.duration) ?? "—").font(Typography.rowNumeral)
                        Chevron()
                    }
                    .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.s)
                    .frame(minHeight: 48)
                    .background(Palette.inset, in: .rect(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
                }.buttonStyle(PressableStyle()).foregroundStyle(Color.primary)
                Button { selection = nil } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.secondaryText)
                        .frame(width: 36, height: 36)
                        .background(Palette.inset, in: Circle())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Clear selection")
            }
            .transition(.opacity.combined(with: .offset(y: -4)))
        }
    }

    private var spokenSelection: String {
        guard !nights.isEmpty else { return "No recorded nights" }
        let night = nights[selected ?? nights.count - 1]
        let date = night.id.formatted(.dateTime.weekday().day().month().year())
        let duration = value(night).map(Formatting.duration) ?? "No overnight duration"
        return [date, night.status, duration].joined(separator: ", ")
    }

    private func tickAnchor(_ index: Int) -> UnitPoint {
        if index == 0 { return .topLeading }
        return index >= nights.count - 2 ? .topTrailing : .top
    }

    private var bars: some View {
        let striped = scheme == .dark ? Self.darkStripes : Self.lightStripes
        let solid = AnyShapeStyle(LinearGradient(
            colors: [Palette.sleep, Palette.sleep.opacity(0.76)],
            startPoint: .top,
            endPoint: .bottom
        ))
        let known = nights.filter { $0.duration != nil }
        func isEstimate(_ night: NightSummary) -> Bool { night.estimated || (includesNaps && night.day.containsEstimatedSleep) }
        let mixed = known.contains(where: isEstimate) && !known.allSatisfy(isEstimate)
        return Chart {
            ForEach(nights.indices, id: \.self) { index in
                let night = nights[index]
                let estimate = mixed && isEstimate(night)
                if let seconds = value(night), seconds > 0 {
                    RectangleMark(xStart: .value("Night", Double(index) - 0.30),
                                  xEnd: .value("Night", Double(index) + 0.30),
                                  yStart: .value("Baseline", 0.0), yEnd: .value("Hours", grown || reduceMotion ? seconds / 3600 : 0.02))
                        .cornerRadius(5)
                        .foregroundStyle(estimate ? striped : solid)
                        .opacity(selected == nil || selected == index ? 1.0 : 0.38)
                } else {
                    PointMark(x: .value("Night", Double(index)), y: .value("Hours", 0.0))
                        .symbol {
                            if night.duration != nil { Circle().fill(Palette.sleep).frame(width: 6, height: 6) }
                            else { Capsule().fill(Palette.secondaryText).frame(width: 5, height: 1.5) }
                        }
                }
            }
        }
    }

    // Reuse one seamless tile across all estimated nights, including long histories.
    private static let lightStripes = stripes(.light)
    private static let darkStripes = stripes(.dark)

    private static func stripes(_ scheme: ColorScheme) -> AnyShapeStyle {
        let tile = Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.sleep))
            for x in [-8.0, 0.0, 8.0] {
                var stripe = Path()
                stripe.move(to: CGPoint(x: x - 2, y: -2))
                stripe.addLine(to: CGPoint(x: x + 10, y: 10))
                context.stroke(stripe, with: .color(.white.opacity(0.35)), lineWidth: 1.6)
            }
        }.frame(width: 8, height: 8).environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: tile)
        renderer.scale = 3
        guard let image = renderer.uiImage else { return AnyShapeStyle(Palette.sleep) }
        return AnyShapeStyle(ImagePaint(image: Image(uiImage: image)))
    }
}

private struct NightRows: View {
    let nights: [NightSummary]
    let calendar: Calendar
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(nights.indices.reversed(), id: \.self) { i in
                let night = nights[i]
                if i == nights.count - 1 || !calendar.isDate(night.id, equalTo: nights[i+1].id, toGranularity: .month) {
                    Text(night.id, format: .dateTime.month(.wide).year())
                        .font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 14).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                }
                DayLink(day: night.day) {
                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(night.id, format: .dateTime.weekday(.abbreviated)).font(.caption).foregroundStyle(Palette.secondaryText)
                            Text(night.id, format: .dateTime.day()).font(Typography.statNumeral)
                        }
                        .frame(minWidth: 38, alignment: .leading)
                        .padding(.vertical, 6)
                        .padding(.horizontal, 4)
                        .background(Palette.inset, in: .rect(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            if let bed = night.firstBed, let wake = night.lastWake {
                                Text(Formatting.time(bed) + " – " + Formatting.time(wake)).font(.subheadline.weight(.semibold))
                            }
                            Text(detail(night)).font(.caption).foregroundStyle(Palette.secondaryText)
                        }
                        if !type.isAccessibilitySize { Spacer(minLength: 0) }
                        Text(night.duration.map(Formatting.duration) ?? "—").font(Typography.rowNumeral)
                        if !type.isAccessibilitySize { Chevron() }
                    }.monospacedDigit().multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                        .padding(.vertical, 4).contentShape(Rectangle())
                }.buttonStyle(PressableStyle()).foregroundStyle(Color.primary)
                Divider().padding(.leading, type.isAccessibilitySize ? 0 : 54)
            }
        }
    }

    private func detail(_ night: NightSummary) -> String {
        var text: String
        if night.day.noSleepMarked { text = night.day.nightStatus }
        else if night.duration == nil {
            return night.day.naps.isEmpty ? "No night recorded" : "Nap only · " + Formatting.duration(night.napDuration)
        }
        else { text = night.estimated ? "Estimated" : night.source }
        if night.napDuration > 0 { text += " · nap " + Formatting.duration(night.napDuration) }
        return text
    }
}

#if DEBUG
@MainActor private func historyPreview(_ environment: AppEnvironment) -> some View {
    NavigationStack { NightlyHistoryView(model: NightlyHistory(environment: environment)) }
        .environment(Dashboard(environment: environment))
}

#Preview("Typical") { historyPreview(.preview(.irregular)) }
#Preview("No data") { historyPreview(.preview(.empty)) }
#Preview("Motion denied") {
    let motion = FakeMotionHistoryProvider()
    motion.authorization = .denied
    return historyPreview(.preview(.empty, motion: motion))
}
#endif

private struct PreparedNights: Identifiable {
    let simple: ExportFile
    let full: ExportFile
    let start: Date
    let end: Date
    let partial: Bool
    var id: String { simple.name }
}

/// Shows the first rows as they will look in the spreadsheet, then offers the two ways out: a file, or a paste.
private struct ExportNights: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportEveryColumn") private var everyColumn = false
    @State private var copied = false
    let export: PreparedNights

    var body: some View {
        let file = everyColumn ? export.full : export.simple
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    HStack(spacing: Spacing.m) {
                        IconBadge(systemName: "tablecells", tint: Palette.sleep, size: 40, symbolSize: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("^[\(file.rows) row](inflect: true), one per night").font(.title3.weight(.semibold))
                            Group {
                                if export.start == export.end { Text(Formatting.longDay(export.start)) }
                                else { Text(export.start..<export.end, format: .interval.day().month(.abbreviated).year()) }
                            }.font(.subheadline).foregroundStyle(Palette.secondaryText)
                        }
                    }
                    if export.partial {
                        Label("Partial report. A sleep source couldn’t be read.", systemImage: "exclamationmark.circle")
                            .font(.callout.weight(.semibold))
                    }
                    SheetPreview(table: file.table)
                    Toggle(isOn: $everyColumn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Include every column")
                            Text("Adds minutes, exact time offsets and settings").font(.footnote).foregroundStyle(Palette.secondaryText)
                        }
                    }.padding(.vertical, Spacing.xs)
                    VStack(spacing: Spacing.m) {
                        ShareLink(item: file, preview: SharePreview(file.name)) { Label("Save or share CSV", systemImage: "square.and.arrow.up") }
                            .buttonStyle(PrimaryButtonStyle())
                        Button {
                            UIPasteboard.general.string = file.pasteboardText
                            withAnimation { copied = true }
                        } label: {
                            Label(copied ? "Copied. Paste into a spreadsheet" : "Copy as a table", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .contentTransition(.symbolEffect(.replace)).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }
                        .sensoryFeedback(.success, trigger: copied) { _, now in now }
                    }
                    Text("The file opens in Numbers, Excel and Google Sheets. Missing nights stay blank. It holds private sleep data, so choose carefully where it goes.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(22)
            }
            .navigationTitle("Export nights").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onChange(of: everyColumn) { copied = false }
        }
        .presentationDetents([.large])
        .presentationBackground(Palette.background)
    }
}

/// The last few rows, laid out like the sheet they become.
private struct SheetPreview: View {
    @Environment(\.colorScheme) private var scheme
    let table: [[String]]

    var body: some View {
        let rows = [table[0]] + table.dropFirst().suffix(4)
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell.isEmpty ? " " : cell).font(.caption.weight(index == 0 ? .semibold : .regular).monospacedDigit())
                                .foregroundStyle(index == 0 ? Color.primary : Palette.secondaryText)
                                .padding(.horizontal, 10).padding(.vertical, 9).fixedSize()
                        }
                    }
                    .background(index == 0 ? Palette.inset : Color.clear)
                    if index < rows.count - 1 { Divider() }
                }
            }
        }
        .scrollIndicators(.hidden)
        .background(Palette.surface, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(scheme == .dark ? Color.white.opacity(0.08) : Color(hex: 0x171E34).opacity(0.06), lineWidth: 0.75)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview. Columns: " + table[0].joined(separator: ", "))
    }
}
