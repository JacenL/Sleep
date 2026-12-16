import Foundation

/// Research only. Compare component choices in Ingre et al. (2014), Table 2 and
/// Discussion. No fitted sleepiness regression, sleep generator or safety thresholds.
package enum ForecastVariant: AlertnessModel {
    case app
    case fixed5c
    case withUltradian6c(IngreCircadianType)
    case withoutUltradian6d(IngreCircadianType)

    package static let scenarios: [Self] = [.app, .fixed5c] + IngreCircadianType.allCases.flatMap {
        [.withUltradian6c($0), .withoutUltradian6d($0)]
    }

    package func phaseHours(for input: AlertnessInput) -> Double {
        switch self {
        case .app: input.acrophaseHours
        case .fixed5c: ThreeProcessParameters.published.defaultAcrophaseHours
        case .withUltradian6c(let type), .withoutUltradian6d(let type): type.phaseHours
        }
    }

    package func predict(_ input: AlertnessInput, from start: Date, to end: Date,
                         step: TimeInterval) -> [AlertnessSample] {
        var adjusted = input
        adjusted.acrophaseHours = phaseHours(for: input)
        var parameters = ThreeProcessParameters.published
        if case .withoutUltradian6d = self {
            // Removing U removes its offset as well as the oscillation.
            parameters.ultradianMesor = 0
            parameters.ultradianAmplitude = 0
        }
        return ThreeProcessModel(parameters: parameters).predict(adjusted, from: start, to: end, step: step)
    }
}
