import Charts
import SleepScience
import SwiftUI

struct NightlyHistoryLink: View {
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        NavigationLink {
            NightlyHistoryView(model: NightlyHistory(environment: dashboard.environment))
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "calendar.day.timeline.left")
                    .font(.title2.weight(.medium)).foregroundStyle(Palette.sleep)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Sleep history").font(.headline)
                    Text("Browse nights or export a CSV").font(.subheadline).foregroundStyle(Palette.secondaryText)
                }
                Spacer(minLength: 0)
                Chevron()
            }
            .multilineTextAlignment(.leading).foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Sleep history")
        .accessibilityHint("Browse nights or export a CSV")
    }
}

struct NightlyHistoryView: View {
    @State var model: NightlyHistory
    @State private var export: PreparedNights?
    @State private var preparing = false
    @State private var editingRange = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                rangeControl
                if let report = currentReport {
                    if report.incomplete {
                        Label("A sleep source couldn’t be read. This report is partial.", systemImage: "exclamationmark.circle")
                            .font(.callout)
                        Button("Try again") { Task { await model.load() } }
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
            Button("Export CSV") { prepare() }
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
            Picker("Time range", selection: selected) {
                ForEach(values, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Button { editingRange = true } label: {
                let r = model.range(now: .now)
                HStack(spacing: 6) {
                    if r.lowerBound == r.upperBound {
                        Text(r.lowerBound, format: .dateTime.month(.abbreviated).day().year())
                    } else {
                        Text(r.lowerBound..<r.upperBound, format: .interval.day().month(.abbreviated).year())
                    }
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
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
            let file = await Task.detached(priority: .userInitiated) { report.csv() }.value
            if revision == model.revision, currentReport != nil {
                export = PreparedNights(file: file, start: first.id, end: last.id, partial: report.incomplete)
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
    let report: NightlyReport
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Average night").font(.headline)
                Text(report.average.map(Formatting.duration) ?? "—").font(Typography.largeNumeral)
                Text("\(report.count) of \(report.nights.count) nights · \(report.estimatedCount) estimated")
                    .font(.subheadline).foregroundStyle(Palette.secondaryText)
                NightBars(nights: report.nights).id(report.nights.first?.id).padding(.vertical, 8)
                Text(report.nights.count > 30 ? "Tap for details. Swipe for earlier nights." : "Tap a night for details.")
                    .font(.caption).foregroundStyle(Palette.secondaryText)
                Text("Stripes show estimates. The average counts zeros (dots) and skips missing nights (dashes). Naps are separate.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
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
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                if let number = value.as(Double.self) {
                    AxisValueLabel { Text("\(Int(number))h").foregroundStyle(Palette.secondaryText) }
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
        .chartGesture { proxy in
            SpatialTapGesture().onEnded { tap in
                // Keep the selected date after lift so its day link is reachable.
                proxy.selectXValue(at: tap.location.x)
            }
        }
        .frame(height: 145)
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
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Formatting.day(night.id)).font(.subheadline.weight(.semibold))
                            Text(night.status).font(.caption).foregroundStyle(Palette.secondaryText)
                        }
                        Spacer(minLength: 2)
                        Text(value(night).map(Formatting.duration) ?? "—").font(.headline.monospacedDigit())
                        Chevron()
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(PressableStyle())
                Button { selection = nil } label: {
                    Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }.accessibilityLabel("Clear selection")
            }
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
        let solid = AnyShapeStyle(Palette.sleep.gradient)
        return Chart {
            ForEach(nights.indices, id: \.self) { index in
                let night = nights[index]
                let estimate = night.estimated || (includesNaps && night.day.containsEstimatedSleep)
                if let seconds = value(night), seconds > 0 {
                    RectangleMark(xStart: .value("Night", Double(index) - 0.32),
                                  xEnd: .value("Night", Double(index) + 0.32),
                                  yStart: .value("Baseline", 0.0), yEnd: .value("Hours", seconds / 3600))
                        .cornerRadius(4)
                        .foregroundStyle(estimate ? striped : solid)
                        .opacity(selected == nil || selected == index ? 1.0 : 0.45)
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
            for x in [-6.0, 0.0, 6.0] {
                var stripe = Path()
                stripe.move(to: CGPoint(x: x - 2, y: -2))
                stripe.addLine(to: CGPoint(x: x + 8, y: 8))
                context.stroke(stripe, with: .color(.white.opacity(0.45)), lineWidth: 1.5)
            }
        }.frame(width: 6, height: 6).environment(\.colorScheme, scheme)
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
                        .padding(.top, 12).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                }
                DayLink(day: night.day) {
                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(night.id, format: .dateTime.weekday(.abbreviated)).font(.caption).foregroundStyle(Palette.secondaryText)
                            Text(night.id, format: .dateTime.day()).font(.title3.weight(.semibold))
                        }.frame(minWidth: 36, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            if let bed = night.firstBed, let wake = night.lastWake {
                                Text(Formatting.time(bed) + " – " + Formatting.time(wake)).font(.subheadline.weight(.medium))
                            }
                            Text(detail(night)).font(.caption).foregroundStyle(Palette.secondaryText)
                        }
                        if !type.isAccessibilitySize { Spacer(minLength: 0) }
                        Text(night.duration.map(Formatting.duration) ?? "—").font(.headline)
                        if !type.isAccessibilitySize { Chevron() }
                    }.monospacedDigit().multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                        .padding(.vertical, 4).contentShape(Rectangle())
                }.buttonStyle(PressableStyle())
                Divider()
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
    let file: ExportFile
    let start: Date
    let end: Date
    let partial: Bool
    var id: String { file.name }
}

private struct ExportNights: View {
    @Environment(\.dismiss) private var dismiss
    let export: PreparedNights
    var body: some View {
        let file = export.file
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label("^[\(file.rows) row](inflect: true) · CSV", systemImage: "tablecells").font(.title2.bold())
                    Group {
                        if export.start == export.end {
                            Text(export.start, format: .dateTime.month(.abbreviated).day().year())
                        } else {
                            Text(export.start..<export.end, format: .interval.day().month(.abbreviated).year())
                        }
                    }.foregroundStyle(Palette.secondaryText)
                    if export.partial {
                        Label("Partial report. A sleep source couldn’t be read.", systemImage: "exclamationmark.circle")
                            .font(.callout.weight(.semibold))
                    }
                    Text("One row per wake date, including available Health data and estimates. Overnight hours, naps and totals have separate columns. Missing nights stay blank.")
                    Text("This file contains private sleep data. Choose where to save it or who to share it with.")
                        .font(.footnote).foregroundStyle(Palette.secondaryText)
                    ShareLink(item: file, preview: SharePreview(file.name)) {
                        Label("Save or share CSV", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
            }
            .navigationTitle("Export nights").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
