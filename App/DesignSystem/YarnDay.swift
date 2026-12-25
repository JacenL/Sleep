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
    init(_ forecast: DayForecast, width: CGFloat, hour: CGFloat, top: CGFloat, leading: CGFloat = 0.4) {
        self.forecast = forecast
        self.hour = hour
        self.top = top
        left = width * leading
        right = width - 44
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
    /// Hours to rule across the page.
    var hours: [Date] = []

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(cursor, lift) }
        set { cursor = newValue.first; lift = newValue.second }
    }

    static func radius(_ line: DayLine, _ cursor: Double) -> CGFloat { 25 - 9 * CGFloat(cursor / line.length) }

    var body: some View {
        Canvas { context, _ in
            guides(context)
            if let entry { link(CGPoint(x: entry, y: 0), line.point(0), context) }
            if let exit { link(line.point(line.length), exit, context) }
            let dye = Wool.Dye(Palette.thread, in: context.environment)
            if cursor > 0 { Wool.yarn(line.points(from: 0, to: cursor), dye: dye, in: context) }
            if cursor < line.length {
                var ahead = Path()
                ahead.addLines(line.points(from: cursor, to: line.length))
                Wool.running(ahead, dye: dye, in: context)
            }
            if showsBall { ball(context) }
        }
        .accessibilityHidden(true)
    }

    private func guides(_ context: GraphicsContext) {
        // The clock carried across to the yarn, so a time can be followed to its height.
        for mark in hours {
            var path = Path()
            let y = line.y(line.seconds(mark))
            path.move(to: CGPoint(x: line.x(level: 0), y: y))
            path.addLine(to: CGPoint(x: line.x(level: 1), y: y))
            context.stroke(path, with: .color(Palette.secondaryText.opacity(0.22)), lineWidth: 1)
        }
        for level in [line.threshold, line.peak] {
            var path = Path()
            path.move(to: CGPoint(x: line.x(level: level), y: line.top))
            path.addLine(to: CGPoint(x: line.x(level: level), y: line.top + line.height))
            context.stroke(path, with: .color(Palette.secondaryText.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1.5, 5]))
        }
    }

    /// The day's yarn comes off last night's knitting and runs into tonight's. These ends predict nothing, so they are a
    /// single thin strand that can't be taken for the curve.
    private func link(_ start: CGPoint, _ end: CGPoint, _ context: GraphicsContext) {
        var path = Path()
        path.move(to: start)
        let drop = (end.y - start.y) * 0.55
        path.addCurve(to: end, control1: CGPoint(x: start.x, y: start.y + drop), control2: CGPoint(x: end.x, y: end.y - drop))
        context.stroke(path, with: .color(Palette.thread.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }

    private func ball(_ context: GraphicsContext) {
        // It rolls without slipping, so the turn is the distance over the radius.
        Wool.ball(at: line.point(cursor), radius: Self.radius(line, cursor) * (1 + 0.1 * lift), turn: .radians(-Double(line.y(cursor) / 22)),
                  dye: Wool.Dye(Palette.thread, in: context.environment), lift: lift, in: context)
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

    private static var top: CGFloat { 88 }
    private static var foot: CGFloat { 50 }
    /// Where the words over the guides begin.
    private static var header: CGFloat { 30 }
    private static var hour: CGFloat { 27 }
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
                     exit: exit.map { CGPoint(x: geo.size.width * $0, y: geo.size.height) },
                     hours: shownHours(line))
                axisLabels(line)
                hourMarks(line)
                ForEach(placed(line), id: \.event) { place in
                    leader(place, line, covered: hasBall && abs(line.y(line.seconds(place.event.time)) - line.y(cursor)) < Yarn.radius(line, cursor) + 4)
                    label(place.event)
                        .frame(width: line.left - Spacing.screenMargin - 28, height: Self.labelHeight, alignment: .leading)
                        .offset(x: Spacing.screenMargin, y: place.y - Self.labelHeight / 2)
                        .opacity(dragged == nil ? 1 : 0.35)
                }
                if hasBall { ballLabel(line, cursor) }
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

    /// What the ball stands for. At rest that is the exact figure for now, the one at the top of the page. Under a finger it
    /// is the nearest point of the curve, which right after waking can be a percent or two away from it.
    private func shown(_ line: DayLine, _ cursor: Double) -> (time: Date, percent: String)? {
        let figure: (Date, Double)? = if dragged == nil, let live = forecast.nowPercent { (now, live) } else {
            line.sample(cursor).map { ($0.time, RestedPeak.percent($0.alertness, referencePeak: forecast.referencePeak)) }
        }
        return figure.map { ($0.0, $0.1.formatted(.percent.precision(.fractionLength(0)))) }
    }

    private func handle(_ line: DayLine, _ cursor: Double) -> some View {
        let shown = shown(line, cursor)
        return Color.clear
            .frame(width: 72, height: 72)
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
            .accessibilityValue(shown.map { Formatting.time($0.time) + ", " + $0.percent + " of your rested peak" } ?? "")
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

    /// What moving across the page means, read along one line above the yarn.
    private func axisLabels(_ line: DayLine) -> some View {
        func guideLabel(_ text: String, _ level: Double) -> some View {
            Text(text).multilineTextAlignment(.leading).fixedSize()
                .padding(.horizontal, 4)
                // The strand from last night can pass behind.
                .background(Palette.background)
                .frame(width: 60, height: 34, alignment: .bottomLeading)
                .offset(x: line.x(level: level) - 8, y: Self.header)
        }
        return ZStack(alignment: .topLeading) {
            Text("Predicted\nenergy").fixedSize()
                .frame(height: 34, alignment: .bottomLeading)
                .offset(x: Spacing.screenMargin, y: Self.header)
            guideLabel("Lower", line.threshold)
            guideLabel("Rested\npeak", line.peak)
        }
        .font(.caption.weight(.medium)).foregroundStyle(Palette.secondaryText)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }

    /// The ball says what it is: the moment it stands for, and how much energy is predicted there.
    private func ballLabel(_ line: DayLine, _ cursor: Double) -> some View {
        let shown = shown(line, cursor)
        return VStack(alignment: .trailing, spacing: 0) {
            Text(dragged == nil ? "Now" : shown.map { Formatting.time($0.time) } ?? "").font(Typography.rowNumeral)
            Text(shown?.percent ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.thread)
        }
        .monospacedDigit().fixedSize()
        .padding(.horizontal, 6).padding(.vertical, 2)
        // Hides the hour lines behind the words.
        .background(Palette.background.opacity(0.92), in: .rect(cornerRadius: 6))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .opacity(arrived || reduceMotion ? 1 : 0)
        .modifier(Beside(line: line, cursor: cursor))
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Next to the ball on the side with room, and up or down to where the yarn isn't going.
    private struct Beside: ViewModifier, Animatable {
        let line: DayLine
        var cursor: Double
        nonisolated var animatableData: Double { get { cursor } set { cursor = newValue } }
        func body(content: Content) -> some View {
            let ball = line.point(cursor), gap = Yarn.radius(line, cursor) + 6
            let isLeft = ball.x - gap > 176
            let slant = max(-1, min(1, line.heading(cursor) / 1.5)) * (isLeft ? 1 : -1)
            content
                .frame(width: 100, alignment: isLeft ? .trailing : .leading)
                .position(x: isLeft ? ball.x - gap - 50 : ball.x + gap + 50, y: ball.y + slant * 22)
        }
    }

    /// The clock down the left, from waking on, wherever no event is already telling the time.
    private func hourMarks(_ line: DayLine) -> some View {
        ForEach([forecast.wake] + shownHours(line), id: \.self) { mark in
            Text(Formatting.time(mark)).font(.caption.monospacedDigit()).foregroundStyle(Palette.secondaryText)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .frame(height: 20)
                .offset(x: Spacing.screenMargin, y: line.y(line.seconds(mark)) - 10)
        }
        .accessibilityHidden(true)
    }

    private func shownHours(_ line: DayLine) -> [Date] {
        let taken = placed(line).map(\.y)
        return Self.marks(from: forecast.wake, to: forecast.bedtime, calendar: .current)
            .filter { mark in
                let y = line.y(line.seconds(mark))
                return y - Self.top > 24 && taken.allSatisfy { abs($0 - y) > Self.labelHeight / 2 + 14 }
            }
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
                path.move(to: CGPoint(x: line.left - 24, y: place.y))
                path.addLine(to: CGPoint(x: min(knot.x - 8, line.left - 10), y: knot.y))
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
