import SleepScience
import SwiftUI

/// Tonight held between two needles. Move either one and tomorrow's predicted day moves with it. Nothing is saved: it
/// answers "what if I stayed up?" with the same forecast as Today.
struct TonightTrial: View {
    @Environment(\.dynamicTypeSize) private var size
    let data: Dashboard.Snapshot
    let planned: SleepPlan.Night
    /// The weekday, if this one has a wake time of its own.
    let exception: String?
    /// The plan on this page differs from the saved one.
    let isUnsaved: Bool
    /// Offered once a different wake time has been tried.
    let useWake: (ClockTime) -> Void

    @State private var bed: Date
    @State private var wake: Date
    @State private var usual: DayForecast?
    @State private var tried: DayForecast?
    @State private var usualFor: Question?

    private struct Question: Equatable {
        var night: DateInterval?
        let planned: SleepPlan.Night
        let asOf: Date
    }

    init(data: Dashboard.Snapshot, planned: SleepPlan.Night, exception: String? = nil, isUnsaved: Bool = false,
         useWake: @escaping (ClockTime) -> Void) {
        self.data = data
        self.planned = planned
        self.exception = exception
        self.isUnsaved = isUnsaved
        self.useWake = useWake
        _bed = State(initialValue: planned.bed)
        _wake = State(initialValue: planned.wake)
    }

    private var night: DateInterval { DateInterval(start: min(bed, wake), end: wake) }
    private var isChanged: Bool { bed != planned.bed || wake != planned.wake }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DurationText(night.duration, size: 46)
            Text(Calendar.current.isDateInToday(planned.bed) || planned.bed < data.createdAt ? "in bed tonight" : "in bed the next night")
                .font(.title3).padding(.top, 2)
            Loom(bed: $bed, wake: $wake, planned: planned, earliest: data.createdAt)
                .padding(.top, Spacing.xl)
            Text(isUnsaved && !isChanged ? "The plan has changed. Tap Save to keep it." : "Drag a needle to try a different night. Trying one saves nothing and sets no alarm.")
                .font(.footnote).foregroundStyle(Palette.secondaryText).fixedSize(horizontal: false, vertical: true).padding(.top, Spacing.m)

            RunningStitch().padding(.vertical, Spacing.block)

            if let tried, let usual {
                BlockTitle("Tomorrow, if you do")
                peak(tried).padding(.top, 2)
                if tried.schedule.isDefault || tried.filledNightCount > 0 {
                    Text("Limited data").font(.footnote).foregroundStyle(Palette.secondaryText).padding(.top, 2)
                }
                TomorrowStrip(tried: tried, usual: usual, planned: planned).padding(.top, Spacing.l)
                compare(usual)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 190)
            }
        }
        .animation(.snappy(duration: 0.25), value: isChanged)
        .task(id: Question(night: night, planned: planned, asOf: data.createdAt)) { await forecast() }
        .onChange(of: planned) { bed = planned.bed; wake = planned.wake }
    }

    private func peak(_ day: DayForecast) -> some View {
        Text("Highest at about " + percent(day) + " of your rested peak" + top(day))
            .font(.title3).monospacedDigit().contentTransition(.numericText())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("tomorrow-peak")
    }

    private func compare(_ usual: DayForecast) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(isChanged ? "Dotted: your planned night, about " + percent(usual) + top(usual) + "." : "This is your planned night.")
                .font(.footnote).foregroundStyle(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.xl))
            layout {
                Button("Back to the plan") {
                    withAnimation(.spring(duration: 0.45, bounce: 0.2)) { bed = planned.bed; wake = planned.wake }
                }
                if wake != planned.wake {
                    let time = ClockTime(of: wake, in: .current)
                    Button(exception.map { "Wake at " + time.description + " on " + $0 } ?? "Always wake at " + time.description) { useWake(time) }
                }
            }
            .buttonStyle(.borderless).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            // Keeps its place, so the page doesn't jump under the finger.
            .opacity(isChanged ? 1 : 0).disabled(!isChanged).accessibilityHidden(!isChanged)
        }
        .padding(.top, Spacing.m)
    }

    private func percent(_ day: DayForecast) -> String { (day.todayPercent).formatted(.percent.precision(.fractionLength(0))) }
    private func top(_ day: DayForecast) -> String {
        day.curve.filter { !$0.isAsleep }.max { $0.alertness < $1.alertness }.map { ", around " + Formatting.time($0.time) } ?? ""
    }

    private func forecast() async {
        let (data, night, plan) = (data, night, DateInterval(start: min(planned.bed, planned.wake), end: planned.wake))
        let about = Question(planned: planned, asOf: data.createdAt)
        let (first, stale) = (tried == nil, usualFor != about)
        let result = await Task.detached(priority: .userInitiated) {
            (data.forecast(trying: night), stale ? data.forecast(trying: plan) : nil)
        }.value
        // A newer night has been tried since.
        guard !Task.isCancelled else { return }
        if let baseline = result.1 { (usual, usualFor) = (baseline, about) }
        withAnimation(first ? nil : .smooth(duration: 0.3)) { tried = result.0 }
    }
}

/// The night's stitches with a needle through each end.
private struct Loom: View {
    @Binding var bed: Date
    @Binding var wake: Date
    let planned: SleepPlan.Night
    let earliest: Date

    private static let step: TimeInterval = 15 * 60
    private static let reach: TimeInterval = 3 * 3600
    private static let shortest: TimeInterval = 2 * 3600
    private static let band: CGFloat = 40
    private static let top: CGFloat = 46

    private var start: Date { planned.bed.addingTimeInterval(-Self.reach) }
    private var length: TimeInterval { planned.wake.addingTimeInterval(Self.reach).timeIntervalSince(start) }

    @State private var held: Edge?
    private enum Edge { case bed, wake }

    var body: some View {
        GeometryReader { geo in
            let x: (Date) -> CGFloat = { date in geo.size.width * date.timeIntervalSince(start) / length }
            ZStack(alignment: .topLeading) {
                Stitches(from: bed.timeIntervalSince(start) / length, to: wake.timeIntervalSince(start) / length, columns: Int(length / Self.step))
                    .frame(height: Self.band).offset(y: Self.top)
                clock(x)
                needle(.bed, x(bed), geo.size.width)
                needle(.wake, x(wake), geo.size.width)
            }
            .coordinateSpace(.named("loom"))
        }
        .frame(height: Self.top + Self.band + 26)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: held == nil ? nil : [bed, wake]) { old, new in old != nil && new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: held)
    }

    private func clock(_ x: @escaping (Date) -> CGFloat) -> some View {
        let marks = YarnDay<EmptyView>.marks(from: start, to: start.addingTimeInterval(length), calendar: .current)
        return ForEach(marks, id: \.self) { mark in
            Text(mark, format: .dateTime.hour(.twoDigits(amPM: .omitted))).font(.caption2.weight(.medium)).foregroundStyle(Palette.secondaryText)
                .fixedSize().position(x: x(mark), y: Self.top + Self.band + 16)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge).accessibilityHidden(true)
    }

    private func needle(_ edge: Edge, _ x: CGFloat, _ width: CGFloat) -> some View {
        let date = edge == .bed ? bed : wake
        return ZStack(alignment: .bottom) {
            WoodenNeedle().frame(width: 15, height: Self.band + 22)
                .rotationEffect(.degrees((edge == .bed ? -5 : 5) * (held == edge ? 0.2 : 1)), anchor: .bottom)
                .scaleEffect(held == edge ? 1.06 : 1, anchor: .bottom)
            Text(Formatting.time(date)).font(Typography.rowNumeral).contentTransition(.numericText())
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .fixedSize().offset(y: -(Self.band + 24))
        }
        .frame(width: 60, height: Self.top + Self.band, alignment: .bottom)
        .contentShape(Rectangle())
        .position(x: x, y: (Self.top + Self.band) / 2 + 3)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("loom"))
                .onChanged { value in
                    if held == nil { withAnimation(.snappy(duration: 0.2)) { held = edge } }
                    move(edge, to: start.addingTimeInterval(length * value.location.x / width))
                }
                .onEnded { _ in withAnimation(.spring(duration: 0.35, bounce: 0.3)) { held = nil } })
        .accessibilityElement()
        .accessibilityLabel(edge == .bed ? "Bedtime to try" : "Wake time to try")
        .accessibilityValue(Formatting.time(date))
        .accessibilityAdjustableAction { direction in
            move(edge, to: date.addingTimeInterval(direction == .increment ? Self.step : -Self.step))
        }
        .accessibilityIdentifier(edge == .bed ? "try-bed" : "try-wake")
    }

    /// In quarter hours from the planned time, so putting it back is exact.
    private func move(_ edge: Edge, to date: Date) {
        let origin = edge == .bed ? planned.bed : planned.wake
        let snapped = origin.addingTimeInterval((date.timeIntervalSince(origin) / Self.step).rounded() * Self.step)
        let end = start.addingTimeInterval(length)
        withAnimation(.snappy(duration: 0.12)) {
            switch edge {
            case .bed:
                // Not before now: that part of the evening has already been spent awake.
                let floor = max(start, min(earliest, planned.bed))
                bed = min(wake.addingTimeInterval(-Self.shortest), max(floor, snapped))
            case .wake: wake = max(bed.addingTimeInterval(Self.shortest), min(end, snapped))
            }
        }
    }
}

/// Planned stitches: outlines waiting for yarn, a quarter of an hour each.
private struct Stitches: View, Animatable {
    var from: Double
    var to: Double
    let columns: Int

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { from = newValue.first; to = newValue.second }
    }

    var body: some View {
        Canvas { context, size in
            let w = size.width / CGFloat(max(1, columns)), courses = 4, h = size.height / CGFloat(courses)
            var on = Path(), off = Path()
            for course in 0..<courses {
                for column in 0..<columns {
                    let x = (CGFloat(column) + 0.5) * w, y = CGFloat(course) * h
                    var stitch = Path()
                    stitch.move(to: CGPoint(x: x - w * 0.36, y: y + 1.5))
                    stitch.addLine(to: CGPoint(x: x, y: y + h - 1))
                    stitch.addLine(to: CGPoint(x: x + w * 0.36, y: y + 1.5))
                    let middle = (Double(column) + 0.5) / Double(columns)
                    if middle > from && middle < to { on.addPath(stitch) } else { off.addPath(stitch) }
                }
            }
            let night = CGRect(x: size.width * from, y: 0, width: max(0, size.width * (to - from)), height: size.height)
            context.fill(Path(roundedRect: night, cornerRadius: 3), with: .color(Palette.sleep.opacity(0.16)))
            context.stroke(off, with: .color(Palette.secondaryText.opacity(0.26)), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
            context.stroke(on, with: .color(Palette.sleep), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

/// Standing on its point, with its knob at the top.
private struct WoodenNeedle: View {
    var body: some View {
        GeometryReader { geo in
            let wood = LinearGradient(colors: [Color(hex: 0xE6C08A), Color(hex: 0xC99B62), Color(hex: 0x9A6E3E)], startPoint: .leading, endPoint: .trailing)
            ZStack(alignment: .top) {
                Path { path in
                    let (w, h) = (CGFloat(6), geo.size.height), x = geo.size.width / 2
                    path.move(to: CGPoint(x: x - w / 2, y: 6))
                    path.addLine(to: CGPoint(x: x - w / 2, y: h - 13))
                    path.addQuadCurve(to: CGPoint(x: x + w / 2, y: h - 13), control: CGPoint(x: x, y: h + 9))
                    path.addLine(to: CGPoint(x: x + w / 2, y: 6))
                }
                .fill(wood)
                Circle().fill(RadialGradient(colors: [Color(hex: 0xE2B47C), Color(hex: 0x8E6236)], center: .init(x: 0.35, y: 0.3), startRadius: 0, endRadius: 12))
                    .frame(width: 15, height: 15)
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 2, x: 1, y: 2)
        .accessibilityHidden(true)
    }
}

/// Tomorrow from waking to bed for the night being tried, with the planned night dotted behind it.
private struct TomorrowStrip: View {
    let tried: DayForecast
    let usual: DayForecast
    let planned: SleepPlan.Night

    var body: some View {
        // The clock stays put while the night changes, so a later start looks like one.
        let start = planned.wake.addingTimeInterval(-3 * 3600)
        let end = max(usual.bedtime, planned.wake.addingTimeInterval(15 * 3600))
        VStack(alignment: .leading, spacing: 2) {
            Text("Rested peak").font(.caption2).foregroundStyle(Palette.secondaryText)
            Strand(tried: Level(tried, from: start, to: end), usual: Level(usual, from: start, to: end))
                .frame(height: 112)
            Text("Lower energy").font(.caption2).foregroundStyle(Palette.secondaryText)
            GeometryReader { geo in
                ForEach(YarnDay<EmptyView>.marks(from: start, to: end, calendar: .current), id: \.self) { mark in
                    Text(mark, format: .dateTime.hour(.twoDigits(amPM: .omitted))).fixedSize()
                        .position(x: geo.size.width * mark.timeIntervalSince(start) / end.timeIntervalSince(start), y: 9)
                }
            }
            .frame(height: 18).font(.caption2.weight(.medium)).foregroundStyle(Palette.secondaryText).dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Predicted energy tomorrow")
        .accessibilityValue("From waking at " + Formatting.time(tried.wake) + " to " + Formatting.time(tried.bedtime))
        .accessibilityChartDescriptor(AlertnessAudioGraph(forecast: tried))
    }

    /// The curve at evenly spaced fractions of the waking day, so one can turn smoothly into another.
    fileprivate struct Level: VectorArithmetic {
        static let count = 48
        /// First and last position across, then the height at each step.
        var values: [Double]

        init(_ day: DayForecast, from start: Date, to end: Date) {
            let span = end.timeIntervalSince(start)
            let waking = day.curve.filter { $0.time >= day.wake && $0.time <= day.bedtime }
            let sleepy = ThreeProcessParameters.published.sleepinessThreshold
            func height(_ sample: AlertnessSample) -> Double { (sample.alertness - sleepy) / max(day.referencePeak - sleepy, 0.001) }
            values = [day.wake.timeIntervalSince(start) / span, day.bedtime.timeIntervalSince(start) / span]
            values += (0..<Self.count).map { step in
                waking.isEmpty ? 0 : height(waking[(waking.count - 1) * step / (Self.count - 1)])
            }
        }
        private init(values: [Double]) { self.values = values }
        static var zero: Level { Level(values: []) }
        private static func merge(_ a: Level, _ b: Level, _ op: (Double, Double) -> Double) -> Level {
            let n = max(a.values.count, b.values.count)
            return Level(values: (0..<n).map { op($0 < a.values.count ? a.values[$0] : 0, $0 < b.values.count ? b.values[$0] : 0) })
        }
        static func + (a: Level, b: Level) -> Level { merge(a, b, +) }
        static func - (a: Level, b: Level) -> Level { merge(a, b, -) }
        mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
        var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
    }

    fileprivate struct Strand: View, Animatable {
        var tried: Level
        let usual: Level
        nonisolated var animatableData: Level { get { tried } set { tried = newValue } }

        var body: some View {
            Canvas { context, size in
                // Room below the guide, since a short night can go under it.
                let low = min(0, (tried.values + usual.values).dropFirst(2).min() ?? 0, -0.02)
                let high = max(1, tried.values.dropFirst(2).max() ?? 1, usual.values.dropFirst(2).max() ?? 1)
                func y(_ level: Double) -> CGFloat { 5 + (size.height - 10) * (1 - (level - low) / (high - low)) }
                func points(_ level: Level) -> [CGPoint] {
                    guard level.values.count > 3 else { return [] }
                    let heights = level.values.dropFirst(2)
                    return heights.enumerated().map { i, h in
                        CGPoint(x: size.width * (level.values[0] + (level.values[1] - level.values[0]) * Double(i) / Double(heights.count - 1)), y: y(h))
                    }
                }
                for guide in [0.0, 1.0] {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y(guide)))
                    path.addLine(to: CGPoint(x: size.width, y: y(guide)))
                    context.stroke(path, with: .color(Palette.secondaryText.opacity(0.4)), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 6]))
                }
                var before = Path()
                before.addLines(points(usual))
                context.stroke(before, with: .color(Palette.secondaryText.opacity(0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [0.5, 5]))
                var path = Path()
                let line = points(tried)
                path.addLines(line)
                Wool.running(path, dye: Wool.Dye(Palette.thread, in: context.environment), in: context)
                if let top = line.min(by: { $0.y < $1.y }) {
                    let knot = CGRect(x: top.x - 5.5, y: top.y - 5.5, width: 11, height: 11)
                    context.fill(Path(ellipseIn: knot), with: .color(Palette.background))
                    context.stroke(Path(ellipseIn: knot.insetBy(dx: 1.2, dy: 1.2)), with: .color(Palette.thread), lineWidth: 2.5)
                }
            }
        }
    }
}

#Preview("Typical data") {
    let dashboard = Dashboard(environment: .preview())
    ScrollView {
        if let data = dashboard.snapshot, let next = data.plan.week(data.preferences).first { TonightTrial(data: data, planned: next) { _ in }.padding() }
    }
    .background(Palette.background).environment(dashboard).task { await dashboard.refresh() }
}
