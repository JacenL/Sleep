import SleepScience
import SwiftUI

/// What one predicted event means, how it is found, and what it can't say (SCIENCE.md sections 7 and 10).
struct EventDetailView: View {
    let event: EnergyEvent
    let planned: Bool

    var body: some View {
        let sky = Sky(at: event.time)
        CozyList {
            Section {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    HStack(alignment: .center, spacing: Spacing.m) {
                        SkyMarker(sky: sky, date: event.time, isEmphasized: true)
                            .frame(width: 40, height: 40)
                        Text(event.kind == .windDown ? "Planning prompt" : "Model estimate")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text((event.kind == .windDown ? "" : "About ") + Formatting.moment(event.time))
                            .font(Typography.largeNumeral)
                        Text(event.kind.meaning)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .foregroundStyle(.white)
                .padding(Spacing.card)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SkyBackground(sky: sky, starDepth: 0.9))
                .accessibilityElement(children: .combine)
                .listRowInsets(EdgeInsets())
            }
            Section("How it’s worked out") { Text(event.kind.method(planned: planned)) }
            Section {
                Text(event.kind.limits)
            } header: { Text("Keep in mind") } footer: { Text(event.kind.source) }
            if event.kind != .windDown {
                Link("Ingre et al. · Alertness modeling", destination: URL(string: "https://doi.org/10.1371/journal.pone.0108679")!)
            }
            MethodLink()
        }
        .navigationTitle(event.kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension EnergyEvent.Kind {
    var meaning: String {
        switch self {
        case .dailyPeak: "The time today when your predicted alertness is highest."
        case .lowEnergy: "Your predicted alertness may be low around this time."
        case .morningPeak: "A likely high point before the middle of the day."
        case .afternoonDip: "A likely low point between two higher stretches."
        case .eveningPeak: "A likely second high point later in the day."
        case .windDown: "A prompt to start getting ready for bed."
        }
    }

    func method(planned: Bool) -> String {
        let prominence = DisplayConventions.eventProminence.formatted()
        let interval = Formatting.duration(DisplayConventions.sampleInterval)
        switch self {
        case .dailyPeak:
            return "We run the model over your recent sleep, sample the curve every \(interval) from waking to your usual bedtime, and take the highest point."
        case .lowEnergy:
            let threshold = ThreeProcessParameters.published.sleepinessThreshold.formatted()
            return "This is the first time today the curve reaches \(threshold) or less on the model’s own scale. The authors of the model use that level to mark sleepiness."
        case .morningPeak, .afternoonDip, .eveningPeak:
            return "The curve has to turn by at least \(prominence) on the model’s scale to count. That cutoff is our choice, so small wiggles don’t become events."
        case .windDown:
            let lead = Formatting.duration(DisplayConventions.windDownLead)
            return "This is \(lead) before your \(planned ? "planned" : "usual") bedtime. The lead time is our choice."
        }
    }

    var limits: String {
        switch self {
        case .dailyPeak:
            "Models of this kind describe the average person. You may differ. The curve is often fairly flat, so nearby times can be almost as high."
        case .lowEnergy:
            "This is an estimate from your sleep history. Your phone hasn’t measured how you feel."
        case .morningPeak, .afternoonDip, .eveningPeak:
            "Models of this kind describe the average person. You may differ. Many days have no distinct peak or dip in this model, even if you usually notice one."
        case .windDown:
            "It comes from your schedule. It doesn’t predict melatonin or when you’ll feel sleepy."
        }
    }

    var source: String {
        switch self {
        case .lowEnergy: "Threshold from Åkerstedt, Folkard and Portin (2004), page A77."
        case .windDown: "A planning convention of this app."
        default: "Three-process model of alertness, with the parameters in Ingre et al. (2014)."
        }
    }
}

#Preview("Daily peak") {
    let forecast = EnergyForecaster(calendar: .current).forecast(episodes: [], for: .now)
    NavigationStack { EventDetailView(event: forecast.events[0], planned: false) }
}

#Preview("Wind down") {
    let forecast = EnergyForecaster(calendar: .current).forecast(episodes: [], for: .now)
    NavigationStack { EventDetailView(event: forecast.events.last!, planned: true) }
}
