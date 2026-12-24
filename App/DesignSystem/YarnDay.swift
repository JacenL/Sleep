import SleepScience
import SwiftUI

/// Where a waking day falls on the page: time runs down it, and predicted alertness runs across.
struct DayLine {
    let forecast: DayForecast
    /// Seconds since waking, and the height between the two guides from 0 to 1.
    private let samples: [(time: Double, level: Double)]
    let threshold: Double
    let length: Double
    let hour: CGFloat
    let left: CGFloat
    let right: CGFloat
    let top: CGFloat

    /// From the published sleepiness level (or the day's lowest point) up to the rested peak, so the shape is readable.
    /// Both guides are labelled because the axis doesn't start at zero.
    init(_ forecast: DayForecast, width: CGFloat, hour: CGFloat, top: CGFloat, leading: CGFloat = 0.62) {
        self.forecast = forecast
        self.hour = hour
        self.top = top
        left = width * leading
        right = width - 34
        length = max(1, forecast.bedtime.timeIntervalSince(forecast.wake))
        // Samples outside the waking day would pile up at its ends.
        let waking = forecast.curve.filter { $0.time >= forecast.wake && $0.time <= forecast.bedtime }
        let values = waking.map(\.alertness)
        let sleepy = ThreeProcessParameters.published.sleepinessThreshold
        let low = min(sleepy, values.min() ?? .infinity)
        let high = max(forecast.referencePeak, values.max() ?? forecast.referencePeak)
        let range = max(high - low, 0.001)
        samples = waking.map { ($0.time.timeIntervalSince(forecast.wake), ($0.alertness - low) / range) }
        threshold = (sleepy - low) / range
        peak = (forecast.referencePeak - low) / range
    }
    let peak: Double

    var height: CGFloat { CGFloat(length / 3600) * hour }
    func x(level: Double) -> CGFloat { left + (right - left) * level }
    func y(_ time: Double) -> CGFloat { top + CGFloat(time / 3600) * hour }
    func seconds(_ date: Date) -> Double { min(length, max(0, date.timeIntervalSince(forecast.wake))) }
    func time(y: CGFloat) -> Double { min(length, max(0, Double((y - top) / hour) * 3600)) }

    func level(_ time: Double) -> Double {
        guard let next = samples.firstIndex(where: { $0.time >= time }) else { return samples.last?.level ?? 0.5 }
        guard next > 0 else { return samples[0].level }
        let (a, b) = (samples[next - 1], samples[next])
        return a.level + (b.level - a.level) * (time - a.time) / max(b.time - a.time, 0.001)
    }
    func point(_ time: Double) -> CGPoint { CGPoint(x: x(level: level(time)), y: y(time)) }
    /// Which way the yarn is heading at a moment, as a step of one point down the page.
    func heading(_ time: Double) -> CGFloat {
        let (a, b) = (point(max(0, time - 300)), point(min(length, time + 300)))
        return (b.x - a.x) / max(b.y - a.y, 0.001)
    }
    func points(from start: Double, to end: Double) -> [CGPoint] {
        guard end > start else { return [] }
        return [point(start)] + samples.filter { $0.time > start && $0.time < end }.map { CGPoint(x: x(level: $0.level), y: y($0.time)) } + [point(end)]
    }
    func sample(_ time: Double) -> AlertnessSample? {
        let date = forecast.wake.addingTimeInterval(time)
        return forecast.curve.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
    }
}

/// The yarn itself. What has passed is laid down as plied yarn. What is still to come is a running stitch in the same
/// colour, and the ball between them gets smaller as the day is used up. All of it is predicted, past and future.
struct Yarn: View, Animatable {
    let line: DayLine
    /// Seconds since waking. Zero before the day begins, and its whole length once it is over.
    var cursor: Double
    var showsBall = true
    /// Grows a little while it is held.
    var lift: Double = 0
    /// Where the yarn comes off last night's knitting, and where it is heading tonight.
    var entry: CGFloat?
    var exit: CGPoint?

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(cursor, lift) }
        set { cursor = newValue.first; lift = newValue.second }
    }

    static func radius(_ line: DayLine, _ cursor: Double) -> CGFloat { 21 - 8 * CGFloat(cursor / line.length) }

    var body: some View {
        Canvas { context, _ in
            guides(context)
            let start = entry.map { Self.lead(from: CGPoint(x: $0, y: 0), to: line.point(0), heading: line.heading(0)) } ?? []
            if cursor > 0 { ply(start + line.points(from: 0, to: cursor), context) }
            if cursor < line.length || exit != nil {
                var ahead = Path()
                let rest = line.points(from: cursor, to: line.length)
                ahead.addLines((cursor > 0 ? [] : start) + (rest.isEmpty ? [line.point(line.length)] : rest))
                if let exit, let last = ahead.currentPoint {
                    // It keeps its direction as it leaves the day, so the join doesn't show.
                    let drop = (exit.y - last.y) * 0.6
                    ahead.addCurve(to: exit, control1: CGPoint(x: last.x + line.heading(line.length) * drop, y: last.y + drop),
                                   control2: CGPoint(x: exit.x, y: exit.y - drop))
                }
                context.stroke(ahead, with: .color(Palette.thread), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [8, 7]))
            }
            if showsBall { ball(context) }
        }
        .accessibilityHidden(true)
    }

    private func guides(_ context: GraphicsContext) {
        for level in [line.threshold, line.peak] {
            var path = Path()
            path.move(to: CGPoint(x: line.x(level: level), y: line.top))
            path.addLine(to: CGPoint(x: line.x(level: level), y: line.top + line.height))
            context.stroke(path, with: .color(Palette.secondaryText.opacity(0.4)), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 6]))
        }
    }

    /// A slack curve from the edge of the knitting to the first moment awake.
    private static func lead(from start: CGPoint, to end: CGPoint, heading: CGFloat) -> [CGPoint] {
        (0..<14).map { step in
            let t = CGFloat(step) / 14, s = 1 - t, drop = end.y - start.y
            let (c1, c2) = (CGPoint(x: start.x, y: start.y + drop * 0.5), CGPoint(x: end.x - heading * drop * 0.5, y: end.y - drop * 0.5))
            return CGPoint(x: s*s*s*start.x + 3*s*s*t*c1.x + 3*s*t*t*c2.x + t*t*t*end.x,
                           y: s*s*s*start.y + 3*s*s*t*c1.y + 3*s*t*t*c2.y + t*t*t*end.y)
        }
    }

    /// Two strands twisted together: a flat line, then a short slanting mark every few points along it.
    private func ply(_ points: [CGPoint], _ context: GraphicsContext) {
        guard points.count > 1 else { return }
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(Palette.thread), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
        var twists = Path()
        var carried: CGFloat = 0
        for (a, b) in zip(points, points.dropFirst()) {
            let (dx, dy) = (b.x - a.x, b.y - a.y)
            let length = hypot(dx, dy)
            guard length > 0 else { continue }
            let (ux, uy) = (dx / length, dy / length)
            var along = 5 - carried
            while along <= length {
                let c = CGPoint(x: a.x + ux * along, y: a.y + uy * along)
                twists.move(to: CGPoint(x: c.x - uy * 2.4 - ux * 1.8, y: c.y + ux * 2.4 - uy * 1.8))
                twists.addLine(to: CGPoint(x: c.x + uy * 2.4 + ux * 1.8, y: c.y - ux * 2.4 + uy * 1.8))
                along += 5
            }
            carried = (carried + length).truncatingRemainder(dividingBy: 5)
        }
        context.stroke(twists, with: .color(Palette.thread.mix(with: .black, by: 0.35)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
    }

    private func ball(_ context: GraphicsContext) {
        let center = line.point(cursor)
        let radius = Self.radius(line, cursor) * (1 + 0.16 * lift)
        var context = context
        context.translateBy(x: center.x, y: center.y)
        let disc = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
        context.fill(Path(ellipseIn: CGRect(x: -radius - 3, y: -radius - 3, width: radius * 2 + 6, height: radius * 2 + 6)), with: .color(Palette.background))
        context.fill(disc, with: .color(Palette.thread))
        context.clip(to: disc)
        // It rolls without slipping, so the turn is the distance over the radius.
        context.rotate(by: .radians(-Double(line.y(cursor) / 20)))
        let dark = Palette.thread.mix(with: .black, by: 0.35), light = Palette.thread.mix(with: .white, by: 0.35)
        for (turn, color) in [(0.0, dark), (62.0, light), (121.0, dark)] {
            var layer = context
            layer.rotate(by: .degrees(turn))
            if turn > 0 {
                // Each wrap covers part of the one before it.
                layer.fill(Path(ellipseIn: CGRect(x: -radius * 1.25, y: -radius * 0.46, width: radius * 2.5, height: radius * 0.92)), with: .color(Palette.thread))
            }
            var wraps = Path()
            for offset in [-0.36, -0.12, 0.12, 0.36] {
                wraps.move(to: CGPoint(x: -radius * 1.1, y: radius * offset))
                wraps.addQuadCurve(to: CGPoint(x: radius * 1.1, y: radius * offset), control: CGPoint(x: 0, y: radius * offset * 1.9))
            }
            layer.stroke(wraps, with: .color(color), lineWidth: 1.2)
        }
    }
}

/// The day from waking to bed, with what is likely to happen written beside it. Drag the ball to read any moment.
struct YarnDay<EventLabel: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let forecast: DayForecast
    let events: [EnergyEvent]
    let now: Date
    var entry: Double?
    var exit: Double?
    @Binding var reading: AlertnessSample?
    @ViewBuilder let label: (EnergyEvent) -> EventLabel

    @State private var dragged: Double?
    @State private var grip: CGFloat = 0
    /// The ball rolls down to now the first time the day is seen.
    @State private var arrived = false

    private static var top: CGFloat { 48 }
    private static var foot: CGFloat { 50 }
    private static var hour: CGFloat { 23 }
    private static var labelHeight: CGFloat { 46 }

    private var hours: CGFloat { CGFloat(max(1, forecast.bedtime.timeIntervalSince(forecast.wake)) / 3600) }

    var body: some View {
        GeometryReader { geo in
            let line = DayLine(forecast, width: geo.size.width, hour: Self.hour, top: Self.top)
            let resting = line.seconds(now)
            let cursor = dragged ?? (arrived || reduceMotion ? resting : 0)
            let hasBall = now >= forecast.wake && now <= forecast.bedtime
            ZStack(alignment: .topLeading) {
                Yarn(line: line, cursor: cursor, showsBall: hasBall, lift: dragged == nil ? 0 : 1,
                     entry: entry.map { geo.size.width * $0 },
                     exit: exit.map { CGPoint(x: geo.size.width * $0, y: geo.size.height) })
                guideLabels(line)
                hourMarks(line)
                ForEach(placed(line), id: \.event) { place in
                    leader(place, line, covered: hasBall && abs(line.y(line.seconds(place.event.time)) - line.y(cursor)) < Yarn.radius(line, cursor) + 4)
                    label(place.event)
                        .frame(width: max(120, line.left - Spacing.screenMargin - 34), height: Self.labelHeight, alignment: .leading)
                        .offset(x: Spacing.screenMargin, y: place.y - Self.labelHeight / 2)
                        .opacity(dragged == nil ? 1 : 0.35)
                }
                // Without a ball there is nothing to drag, but VoiceOver can still read through the day.
                handle(line, cursor).allowsHitTesting(hasBall)
            }
            .coordinateSpace(.named("day"))
        }
        .frame(height: Self.top + Self.hour * hours + Self.foot)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 1.3, bounce: 0.12)) { arrived = true } }
        .sensoryFeedback(.selection, trigger: dragged.map { Int($0 / 1800) }) { old, new in old != nil && new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: dragged == nil)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: passed) { old, new in old != nil && new != nil }
    }

    /// How many events the ball has rolled past, so each can be felt.
    private var passed: Int? {
        dragged.map { time in events.count { $0.time.timeIntervalSince(forecast.wake) <= time } }
    }

    private func handle(_ line: DayLine, _ cursor: Double) -> some View {
        let sample = line.sample(cursor)
        let percent = sample.map { RestedPeak.percent($0.alertness, referencePeak: forecast.referencePeak).formatted(.percent.precision(.fractionLength(0))) } ?? ""
        return Color.clear
            .frame(width: 64, height: 64)
            .contentShape(Circle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("day"))
                    .onChanged { value in
                        if dragged == nil {
                            grip = value.startLocation.y - line.y(cursor)
                            withAnimation(.spring(duration: 0.25)) { dragged = cursor }
                        }
                        let time = line.time(y: value.location.y - grip)
                        dragged = time
                        reading = line.sample(time)
                    }
                    .onEnded { _ in
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.18)) { dragged = nil; reading = nil }
                    })
            .modifier(Follow(line: line, cursor: cursor))
            .accessibilityElement()
            .accessibilityIdentifier("day-ball")
            .accessibilityLabel("Predicted energy through the day")
            .accessibilityValue(sample.map { Formatting.time($0.time) + ", " + percent + " of your rested peak" } ?? "")
            .accessibilityHint("Swipe up or down to move through the day")
            .accessibilityAdjustableAction { direction in
                let time = min(line.length, max(0, cursor + (direction == .increment ? 1800 : -1800)))
                dragged = time
                reading = line.sample(time)
            }
            .accessibilityAction(named: "Back to now") { dragged = nil; reading = nil }
            .accessibilityChartDescriptor(AlertnessAudioGraph(forecast: forecast))
    }

    /// Keeps the handle on the thread while the ball rolls, rather than cutting the corner.
    private struct Follow: ViewModifier, Animatable {
        let line: DayLine
        var cursor: Double
        nonisolated var animatableData: Double { get { cursor } set { cursor = newValue } }
        func body(content: Content) -> some View { content.position(line.point(cursor)) }
    }

    private func guideLabels(_ line: DayLine) -> some View {
        ZStack(alignment: .topLeading) {
            guideLabel("Lower energy", line.threshold, line, nudge: 8)
            guideLabel("Rested peak", line.peak, line, nudge: 24)
        }
        .font(.caption2).foregroundStyle(Palette.secondaryText)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    /// At whichever end of the day the yarn is further away, so it never runs through the words.
    private func guideLabel(_ text: String, _ level: Double, _ line: DayLine, nudge: CGFloat = 0) -> some View {
        let atTop = abs(line.level(0) - level) > abs(line.level(line.length) - level)
        return Text(text).fixedSize()
            .frame(width: 0, alignment: .trailing)
            .position(x: line.x(level: level) + nudge, y: atTop ? Self.top - 12 : line.top + line.height + 14)
    }

    /// The clock down the left, wherever no event is already telling the time.
    private func hourMarks(_ line: DayLine) -> some View {
        let taken = placed(line).map(\.y)
        let marks = Self.marks(from: forecast.wake, to: forecast.bedtime, calendar: .current)
            .filter { mark in taken.allSatisfy { abs($0 - line.y(line.seconds(mark))) > Self.labelHeight / 2 + 20 } }
        return ForEach(marks, id: \.self) { mark in
            Text(Formatting.time(mark)).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .frame(height: 20)
                .offset(x: Spacing.screenMargin, y: line.y(line.seconds(mark)) - 10)
        }
        .accessibilityHidden(true)
    }

    /// Every third hour on the clock, found with the calendar so a clock change can't shift them.
    static func marks(from start: Date, to end: Date, calendar: Calendar) -> [Date] {
        var marks: [Date] = []
        calendar.enumerateDates(startingAfter: start, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) { date, _, stop in
            guard let date, date < end else { stop = true; return }
            if calendar.component(.hour, from: date).isMultiple(of: 3) { marks.append(date) }
        }
        return marks
    }

    private struct Place { let event: EnergyEvent; let y: CGFloat }

    /// Labels sit at their own time where they can, and move down just enough where two would touch.
    private func placed(_ line: DayLine) -> [Place] {
        var ys = events.map { line.y(line.seconds($0.time)) }
        for i in ys.indices.dropFirst() { ys[i] = max(ys[i], ys[i - 1] + Self.labelHeight + 4) }
        let floor = line.top + line.height + Self.foot - Self.labelHeight / 2
        for i in ys.indices.reversed() { ys[i] = min(ys[i], (i == ys.count - 1 ? floor : ys[i + 1] - Self.labelHeight - 4)) }
        return zip(events, ys).map { Place(event: $0, y: $1) }
    }

    /// A fine line from the words to the moment they describe, and a knot in the yarn there.
    private func leader(_ place: Place, _ line: DayLine, covered: Bool) -> some View {
        let knot = line.point(line.seconds(place.event.time))
        return ZStack {
            Path { path in
                path.move(to: CGPoint(x: line.left - 26, y: place.y))
                path.addLine(to: CGPoint(x: min(knot.x - 8, line.left - 12), y: knot.y))
                path.addLine(to: CGPoint(x: knot.x - 8, y: knot.y))
            }
            .stroke(Palette.secondaryText.opacity(0.55), lineWidth: 1)
            Circle().fill(Palette.background).overlay(Circle().strokeBorder(Palette.thread, lineWidth: 2.5)).frame(width: 11, height: 11).position(knot)
                .opacity(covered ? 0 : 1)
        }
        .accessibilityHidden(true)
    }
}

/// A past day's prediction on its side, small enough for a list. The words beside it carry the figures.
struct YarnStrip: View {
    let forecast: DayForecast

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Rested peak").font(.caption2).foregroundStyle(Palette.secondaryText)
            Canvas { context, size in
                let waking = forecast.curve.filter { $0.time >= forecast.wake && $0.time <= forecast.bedtime }
                let sleepy = ThreeProcessParameters.published.sleepinessThreshold
                let low = min(sleepy, waking.map(\.alertness).min() ?? sleepy)
                let high = max(forecast.referencePeak, waking.map(\.alertness).max() ?? low + 1)
                let length = max(1, forecast.bedtime.timeIntervalSince(forecast.wake))
                func y(_ value: Double) -> CGFloat { 3 + (size.height - 6) * (1 - (value - low) / max(high - low, 0.001)) }
                for guide in [sleepy, forecast.referencePeak] {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y(guide)))
                    path.addLine(to: CGPoint(x: size.width, y: y(guide)))
                    context.stroke(path, with: .color(Palette.secondaryText.opacity(0.4)), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 6]))
                }
                var path = Path()
                path.addLines(waking.map { CGPoint(x: size.width * $0.time.timeIntervalSince(forecast.wake) / length, y: y($0.alertness)) })
                context.stroke(path, with: .color(Palette.thread), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 104)
            Text("Lower energy").font(.caption2).foregroundStyle(Palette.secondaryText)
            HStack {
                Text("Woke " + Formatting.time(forecast.wake))
                Spacer()
                Text("Bed " + Formatting.time(forecast.bedtime))
            }
            .font(.footnote).foregroundStyle(Palette.secondaryText).padding(.top, Spacing.s)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Predicted energy, from " + Formatting.time(forecast.wake) + " to " + Formatting.time(forecast.bedtime))
        .accessibilityChartDescriptor(AlertnessAudioGraph(forecast: forecast))
    }
}
