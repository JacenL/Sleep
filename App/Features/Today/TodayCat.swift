import CoreHaptics
import SleepScience
import SwiftUI

/// The cat that lives on last night's knitting. It sits up when predicted energy is high, sinks as it falls, and sleeps
/// outside the waking day. It repeats what the page already says, so it can be switched off without losing anything.
struct TodayCat: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 sitting up, 1 asleep.
    let rest: Double
    /// Where the ball is while a finger holds it, from -1 to 1 each way.
    let watching: CGPoint?
    /// Seconds before it hops down into place, or nil if it is already there.
    var hop: Double?
    @AppStorage(CatCoat.key) private var coat = CatCoat.grey.rawValue
    @State private var blink = false
    @State private var glance = CGPoint(x: 0.5, y: 0.7)
    @State private var isStroked = false
    @State private var isOnScreen = true
    @State private var purr = Purr()
    @State private var strokes = 0
    @State private var landed = false
    @State private var stirred = Date.distantPast
    @State private var isStirring = false

    var body: some View {
        if let coat = CatCoat(rawValue: coat) {
            // Drawn again only while something moves. Felt is slow to draw, and most of the time a cat sits still.
            TimelineView(.animation(minimumInterval: isAsleep ? 1 / 8 : 1 / 20, paused: isStill || !isOnScreen || !(isAsleep || isStirring))) { time in
                let motion = motion(at: time.date)
                CatFigure(pose: pose, coat: coat, width: Self.width, breath: motion.breath, swing: motion.swing)
            }
            .animation(.spring(duration: 0.55, bounce: 0.18), value: rest)
            .animation(.easeOut(duration: 0.18), value: isStroked)
            .contentShape(Reach(rest: rest))
            .offset(y: landed || reduceMotion || hop == nil ? 0 : -46)
            .opacity(landed || reduceMotion || hop == nil ? 1 : 0)
            .onAppear { if let hop { withAnimation(.spring(duration: 0.5, bounce: 0.42).delay(hop)) { landed = true } } }
            // A press rather than a drag, so scrolling can still begin on it.
            .onLongPressGesture(minimumDuration: 60, maximumDistance: 90) {} onPressingChanged: { stroke($0) }
            .onScrollVisibilityChange(threshold: 0.1) { isOnScreen = $0 }
            .onDisappear { purr.stop(); isStroked = false }
            .task(id: reduceMotion) { if !reduceMotion { await fidget() } }
            .accessibilityElement()
            .accessibilityLabel("Cat, " + mood)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Purrs when stroked")
            .accessibilityAction { stroke(true); stroke(false) }
            .accessibilityIdentifier("cat")
        }
    }

    static let width: CGFloat = 116

    /// Only its body can be stroked: its tail, and the space over it when it lies down, belong to what is behind.
    private struct Reach: Shape {
        let rest: Double
        func path(in rect: CGRect) -> Path {
            let feet = rect.height - TodayCat.hang, tall = feet * (0.94 - 0.42 * rest)
            return Path(CGRect(x: 0, y: feet - tall, width: rect.width * 0.86, height: tall))
        }
    }
    /// How far its tail hangs below its feet.
    static var hang: CGFloat { CatFigure.hang * width / CatFigure.size.width }

    private var isAsleep: Bool { rest > 0.9 }
    private var isStill: Bool { reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled }
    private static let stir: TimeInterval = 4.5

    /// Slow breathing while it sleeps. Awake, one swish of the tail that starts and ends still.
    private func motion(at date: Date) -> (breath: Double, swing: Double) {
        guard !isStill else { return (0, 0) }
        let time = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
        if isAsleep { return (sin(time * 0.9), 0) }
        let passed = date.timeIntervalSince(stirred)
        guard passed > 0, passed < Self.stir else { return (0, 0) }
        let swell = pow(sin(passed / Self.stir * .pi), 2)
        return (0, swell * (7 * sin(passed * 2.1) + 1.5 * sin(passed * 4.6)))
    }

    private func swish() {
        guard !isStirring, !isStill else { return }
        stirred = .now
        isStirring = true
        Task {
            try? await Task.sleep(for: .seconds(Self.stir))
            isStirring = false
        }
    }

    private var mood: String { isAsleep ? "asleep" : rest > 0.4 ? "dozing" : "sitting up" }

    private var pose: CatPose {
        let lids = isAsleep ? 0 : max(0.34, 1 - rest * 0.95)
        return CatPose(rest: rest, eyes: blink ? 0 : lids, look: watching ?? glance, bliss: isStroked ? 1 : 0)
    }

    private func stroke(_ pressing: Bool) {
        if pressing {
            strokes += 1
            isStroked = true
            purr.start()
            swish()
        } else {
            // It goes on purring for a moment after the hand has left.
            let mine = strokes
            Task {
                try? await Task.sleep(for: .seconds(1.4))
                guard mine == strokes else { return }
                isStroked = false
                purr.stop()
            }
        }
    }

    /// Blinks, looks from the yarn to you and back, and now and then swishes its tail.
    private func fidget() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(.random(in: 2.4...5.5)))
            guard !Task.isCancelled else { return }
            guard isOnScreen, !isAsleep else { continue }
            if Int.random(in: 0..<3) == 0 { swish() }
            withAnimation(.easeIn(duration: 0.07)) { blink = true }
            try? await Task.sleep(for: .seconds(0.12))
            withAnimation(.easeOut(duration: 0.13)) { blink = false }
            if Bool.random() {
                withAnimation(.spring(duration: 0.6)) {
                    glance = [CGPoint(x: 0.5, y: 0.7), CGPoint(x: 0, y: 0), CGPoint(x: -0.7, y: 0.2), CGPoint(x: 0.6, y: 0.1)].randomElement()!
                }
            }
        }
    }
}

extension CatCoat {
    /// Where the choice is kept. Anything that isn't a coat means no cat.
    static let key = "cat"
}

/// A purr you can feel: soft taps about 24 times a second, swelling and fading with each breath.
@MainActor private final class Purr {
    private var engine: CHHapticEngine?
    private var player: CHHapticAdvancedPatternPlayer?

    func start() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics, player == nil else { return }
        do {
            let engine = try self.engine ?? CHHapticEngine()
            engine.isAutoShutdownEnabled = true
            self.engine = engine
            try engine.start()
            let breath = 2.6, rate = 24.0
            let events = (0..<Int(breath * rate)).map { beat in
                let time = Double(beat) / rate, phase = time / breath
                // In for a little less than half the time, out for the rest, and quieter on the way out.
                let swell = phase < 0.45 ? sin(phase / 0.45 * .pi) : 0.7 * sin((phase - 0.45) / 0.55 * .pi)
                return CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(0.16 + 0.34 * swell)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.12),
                ], relativeTime: time)
            }
            let player = try engine.makeAdvancedPlayer(with: CHHapticPattern(events: events, parameters: []))
            player.loopEnabled = true
            player.loopEnd = breath
            try player.start(atTime: CHHapticTimeImmediate)
            self.player = player
        } catch {
            // Without the feeling there is still the face.
            player = nil
        }
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }
}

#Preview {
    HStack { ForEach([0.0, 0.5, 1.0], id: \.self) { TodayCat(rest: $0, watching: nil) } }.padding().background(Palette.background)
}
