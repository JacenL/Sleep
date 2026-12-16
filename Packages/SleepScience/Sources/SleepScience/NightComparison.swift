import Foundation

/// Paired agreement with an independent diary. Missing predictions and explicit
/// zeros are counted separately, never converted to interval endpoints.
public struct NightComparison: Sendable {
    public enum Outcome: Sendable {
        case interval(DateInterval)
        case zero
        case missing
    }

    public struct Errors: Sendable {
        public let meanSignedMinutes: Double
        public let meanAbsoluteMinutes: Double
        public let medianAbsoluteMinutes: Double

        fileprivate init?(_ seconds: [Double]) {
            guard !seconds.isEmpty else { return nil }
            let absolute = seconds.map { abs($0) / 60 }.sorted()
            let count = seconds.count
            meanSignedMinutes = seconds.reduce(0, +) / (60 * Double(count))
            meanAbsoluteMinutes = absolute.reduce(0, +) / Double(count)
            medianAbsoluteMinutes = (absolute[(count - 1) / 2] + absolute[count / 2]) / 2
        }
    }

    public private(set) var nights = 0
    public private(set) var diaryZeros = 0
    public private(set) var missing = 0
    public private(set) var missingOnDiaryZeros = 0
    public private(set) var falseZeros = 0
    public private(set) var falseIntervals = 0
    public private(set) var matchingZeros = 0
    public var pairs: Int { bed.count }
    public var bedtime: Errors? { Errors(bed) }
    public var riseTime: Errors? { Errors(rise) }
    public var duration: Errors? { Errors(length) }
    private var bed: [Double] = []
    private var rise: [Double] = []
    private var length: [Double] = []

    public init() {}

    /// A nil diary interval means a reported all-nighter. Do not submit nights
    /// without a diary reference. Signed error is phone minus diary.
    public mutating func add(diary: DateInterval?, phone: Outcome) {
        nights += 1
        if diary == nil { diaryZeros += 1 }
        switch (diary, phone) {
        case (_, .missing):
            missing += 1
            if diary == nil { missingOnDiaryZeros += 1 }
        case (nil, .zero): matchingZeros += 1
        case (.some, .zero): falseZeros += 1
        case (nil, .interval): falseIntervals += 1
        case (.some(let reference), .interval(let estimate)):
            bed.append(estimate.start.timeIntervalSince(reference.start))
            rise.append(estimate.end.timeIntervalSince(reference.end))
            length.append(estimate.duration - reference.duration)
        }
    }
}
