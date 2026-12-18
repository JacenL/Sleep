import SleepScience
import SwiftUI

/// The predicted curve for one waking day, drawn as a hill under the sky. Nothing on it is measured, so it is always a
/// line over a sky, and recorded sleep is always a bar (DESIGN.md, "Measured vs predicted").
struct EnergyCurve: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let forecast: DayForecast
    let sky: Sky
    var events: [EnergyEvent] = []
    /// The moment under the sun: now, or wherever the finger is.
    var cursor: AlertnessSample?
    var isScrubbing = false
    /// Called with the sample under a sideways drag, then with nil when the finger lifts.
    var onScrub: ((AlertnessSample?) -> Void)?
    @State private var drawn = false

    private static let labelRoom: CGFloat = 46

    /// From the published sleepiness level (or the day's lowest point) up to the rested peak, so the shape is
    /// readable. Both ends are labelled because the axis doesn't start at zero.
    private var range: ClosedRange<Double> {
        let values = forecast.curve.map(\.alertness)
        let low = min(ThreeProcessParameters.published.sleepinessThreshold, values.min() ?? .infinity)
        return low...max(forecast.referencePeak, values.max() ?? forecast.referencePeak)
    }

    private func x(_ date: Date) -> Double {
        let span = forecast.bedtime.timeIntervalSince(forecast.wake)
        return span > 0 ? min(1, max(0, date.timeIntervalSince(forecast.wake) / span)) : 0
    }

    private func height(_ alertness: Double) -> Double {
        let range = range
        return (alertness - range.lowerBound) / max(range.upperBound - range.lowerBound, 0.001)
    }

    var body: some View {
        // Samples outside the waking day would pile up on the edges.
        let points = edgeToEdge(forecast.curve.filter { $0.time >= forecast.wake && $0.time <= forecast.bedtime }
            .map { CGPoint(x: x($0.time), y: height($0.alertness)) })
        let shown = drawn || reduceMotion
        GeometryReader { geo in
            let plot = CGRect(x: 0, y: Self.labelRoom, width: geo.size.width, height: max(1, geo.size.height - Self.labelRoom - 26))
            ZStack(alignment: .topLeading) {
                CurveShape(points: points, plot: plot, closed: true)
                    .fill(LinearGradient(colors: [sky.hill.opacity(0.35), sky.hill], startPoint: .init(x: 0.5, y: plot.minY / geo.size.height), endPoint: .bottom))
                guide("Rested peak", at: height(forecast.referencePeak), in: plot)
                guide("Lower energy", at: height(ThreeProcessParameters.published.sleepinessThreshold), in: plot)
                // The line is drawn over a hill that is already there.
                Group {
                    line(points, plot).opacity(0.4)
                    line(points, plot).mask(alignment: .trailing) {
                        // What is left of the day stays bright.
                        Rectangle().frame(width: geo.size.width * (1 - (cursor.map { x($0.time) } ?? 0.0)))
                    }
                    ForEach(labels(width: geo.size.width), id: \.event) { label in
                        mark(label.event, showsTime: label.showsTime, width: geo.size.width, in: plot)
                    }
                }
                .mask(alignment: .leading) { Rectangle().frame(width: shown ? geo.size.width : 0).padding(.vertical, -40) }
                if let cursor {
                    // The line stops at the lower guide. Any further and it crosses that label in the morning.
                    AlongCurve(position: shown ? x(cursor.time) : 0, points: points, plot: plot,
                               ground: plot.maxY - plot.height * height(ThreeProcessParameters.published.sleepinessThreshold)) {
                        SkyMarker(sky: sky, date: cursor.time)
                    }
                }
            }
            .contentShape(Rectangle())
            .modifier(Scrubbing(isOn: onScrub != nil) { location in
                guard let location else { onScrub?(nil); return }
                let target = forecast.wake.addingTimeInterval(Double(location / geo.size.width) * forecast.bedtime.timeIntervalSince(forecast.wake))
                onScrub?(forecast.curve.min { abs($0.time.timeIntervalSince(target)) < abs($1.time.timeIntervalSince(target)) })
            })
        }
        // Labels inside the drawing would collide at the largest sizes. The schedule lists the same times in full size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear { withAnimation(.smooth(duration: 1.1)) { drawn = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Predicted alertness from wake to bedtime")
        .accessibilityChartDescriptor(AlertnessAudioGraph(forecast: forecast))
    }

    /// The last sample can fall a few minutes short of bedtime, which left a sliver of sky at the edge.
    private func edgeToEdge(_ points: [CGPoint]) -> [CGPoint] {
        guard let first = points.first, let last = points.last else { return [] }
        return [CGPoint(x: 0, y: first.y)] + points + [CGPoint(x: 1, y: last.y)]
    }

    /// Warm where alertness is predicted high and cool where it is low, by height and not by time.
    private func line(_ points: [CGPoint], _ plot: CGRect) -> some View {
        CurveShape(points: points, plot: plot, closed: false)
            .stroke(LinearGradient(stops: [.init(color: Color(hex: 0xFFD596), location: 0.15), .init(color: Color(hex: 0xE9B68E), location: 0.5), .init(color: Color(hex: 0x9FB4EE), location: 0.95)],
                                   startPoint: .top, endPoint: .bottom),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    private func guide(_ text: String, at height: Double, in plot: CGRect) -> some View {
        let y = plot.maxY - plot.height * height
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.16)).frame(width: plot.width, height: 0.5).offset(y: y)
            // The curve always falls toward bedtime, so the upper right and lower left stay clear of it.
            Text(text).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.9)).fixedSize()
                .frame(width: plot.width - 2 * Spacing.card, alignment: height > 0.5 ? .trailing : .leading)
                .offset(x: Spacing.card, y: y + (height > 0.5 ? -17 : 5))
        }
    }

    private func mark(_ event: EnergyEvent, showsTime: Bool, width: CGFloat, in plot: CGRect) -> some View {
        let center = CGPoint(x: width * x(event.time), y: plot.maxY - plot.height * height(event.alertness ?? 0))
        return ZStack {
            Circle().fill(sky.hill).overlay(Circle().strokeBorder(.white.opacity(0.95), lineWidth: 2)).frame(width: 10, height: 10)
                .position(center)
            if showsTime {
                Text(Formatting.time(event.time)).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white).fixedSize()
                    // Late in the day the curve runs down to the mark from the left, so a time above it would sit on the line.
                    .position(x: min(width - 40, max(40, center.x)), y: center.y + (height(event.alertness ?? 0) < 0.35 ? 18 : -18))
            }
        }
    }

    /// Times are printed left to right and skipped where two would collide or sit under the sun.
    private func labels(width: CGFloat) -> [(event: EnergyEvent, showsTime: Bool)] {
        var last = -CGFloat.infinity
        return events.filter { $0.alertness != nil && $0.time >= forecast.wake && $0.time <= forecast.bedtime }.sorted { $0.time < $1.time }.map { event in
            let position = width * x(event.time)
            let covered = cursor.map { abs(width * x($0.time) - position) < 48 } ?? false
            // The rested-peak label owns the upper right corner.
            let shows = position - last > 64 && !covered && !(position > width - 130 && height(event.alertness ?? 0) > 0.85)
            if shows { last = position }
            return (event, shows)
        }
    }
}

/// The curve in a plot rectangle. Points run 0...1 with y up.
private struct CurveShape: Shape {
    let points: [CGPoint]
    let plot: CGRect
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        let mapped = points.map { CGPoint(x: plot.minX + plot.width * $0.x, y: plot.maxY - plot.height * $0.y) }
        return Path { path in
            path.addLines(mapped)
            guard closed, let first = mapped.first, let last = mapped.last else { return }
            path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
            path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// Moves its content along the curve instead of straight between two points.
private struct AlongCurve<Content: View>: View, Animatable {
    var position: Double
    let points: [CGPoint]
    let plot: CGRect
    let ground: CGFloat
    @ViewBuilder let content: Content

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let y = plot.maxY - plot.height * level
        let x = plot.minX + plot.width * position
        ZStack {
            Rectangle().fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                .frame(width: 1, height: max(0, ground - y)).position(x: x, y: (y + ground) / 2)
            // Whole at waking and at bedtime, where the curve meets the edge of the screen.
            content.position(x: min(plot.maxX - 14, max(plot.minX + 14, x)), y: y)
        }
    }

    private var level: Double {
        guard let next = points.firstIndex(where: { $0.x >= position }) else { return points.last.map { Double($0.y) } ?? 0 }
        guard next > 0 else { return points[0].y }
        let (a, b) = (points[next - 1], points[next])
        return b.x > a.x ? a.y + (b.y - a.y) * (position - a.x) / (b.x - a.x) : b.y
    }
}

private struct Scrubbing: ViewModifier {
    let isOn: Bool
    let moved: (CGFloat?) -> Void

    func body(content: Content) -> some View {
        if isOn { content.gesture(SidewaysDrag(moved: moved)) } else { content }
    }
}

/// Only starts when the finger moves more sideways than down, so the page still scrolls from here.
struct SidewaysDrag: UIGestureRecognizerRepresentable {
    let moved: (CGFloat?) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: moved(context.converter.localLocation.x)
        case .ended, .cancelled, .failed: moved(nil)
        default: break
        }
    }
}

/// Clock times under the hill. The plot spans exactly the predicted waking day.
struct CurveTimes: View {
    @Environment(\.dynamicTypeSize) private var size
    let forecast: DayForecast
    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout())
        layout {
            Label(Formatting.time(forecast.wake), systemImage: "sunrise.fill").accessibilityLabel("Wake \(Formatting.time(forecast.wake))")
            if !size.isAccessibilitySize { Spacer() }
            Label(Formatting.time(forecast.bedtime), systemImage: "bed.double.fill").accessibilityLabel("Usual bedtime \(Formatting.time(forecast.bedtime))")
        }
        .font(.caption.weight(.medium).monospacedDigit()).labelStyle(.titleAndIcon).foregroundStyle(.white.opacity(0.8))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
