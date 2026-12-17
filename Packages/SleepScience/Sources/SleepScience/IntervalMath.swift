import Foundation

/// Set operations on time intervals. Results are sorted, non-overlapping and free of zero-length pieces.
enum IntervalMath {
    /// Union, merging intervals that overlap or touch.
    static func union(_ intervals: [DateInterval]) -> [DateInterval] {
        let sorted = intervals.filter { $0.duration > 0 }.sorted { $0.start < $1.start }
        var result: [DateInterval] = []
        for interval in sorted {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }

    /// `base` minus every interval in `removing`.
    static func subtract(_ base: [DateInterval], _ removing: [DateInterval]) -> [DateInterval] {
        let cuts = union(removing)
        var result: [DateInterval] = []
        for piece in union(base) {
            var remainder = [piece]
            for cut in cuts where cut.end > piece.start && cut.start < piece.end {
                remainder = remainder.flatMap { part -> [DateInterval] in
                    guard cut.end > part.start, cut.start < part.end else { return [part] }
                    var kept: [DateInterval] = []
                    if cut.start > part.start { kept.append(DateInterval(start: part.start, end: cut.start)) }
                    if cut.end < part.end { kept.append(DateInterval(start: cut.end, end: part.end)) }
                    return kept
                }
            }
            result.append(contentsOf: remainder)
        }
        return result.filter { $0.duration > 0 }
    }

    /// Whether `interval` overlaps any member of `set` by a positive duration.
    static func overlapsAny(_ interval: DateInterval, _ set: [DateInterval]) -> Bool {
        set.contains { $0.start < interval.end && interval.start < $0.end }
    }

    /// Total overlap between `interval` and the members of `set` (which must not overlap each other).
    static func overlapDuration(_ interval: DateInterval, _ set: [DateInterval]) -> TimeInterval {
        set.reduce(0) { total, other in
            let start = max(interval.start, other.start)
            let end = min(interval.end, other.end)
            return total + max(0, end.timeIntervalSince(start))
        }
    }

    /// Where `intervals` cover more than half of a centred window of length `window`, clipped to `bounds`. This is a
    /// rolling median of an on/off signal, solved exactly: runs longer than half the window keep their edges and
    /// shorter ones disappear.
    static func majority(of intervals: [DateInterval], within bounds: DateInterval, window: TimeInterval) -> [DateInterval] {
        let length = bounds.duration, half = window / 2
        let spans = union(intervals).compactMap { $0.intersection(with: bounds) }.filter { $0.duration > 0 }
            .map { (start: $0.start.timeIntervalSince(bounds.start), end: $0.end.timeIntervalSince(bounds.start)) }
        guard length > 0, half > 0, !spans.isEmpty else { return [] }

        var before: [TimeInterval] = []
        var sum: TimeInterval = 0
        for span in spans { before.append(sum); sum += span.end - span.start }
        func covered(until t: TimeInterval) -> TimeInterval {
            var low = 0, high = spans.count
            while low < high {
                let middle = (low + high) / 2
                if spans[middle].start < t { low = middle + 1 } else { high = middle }
            }
            guard low > 0 else { return 0 }
            return before[low - 1] + min(t, spans[low - 1].end) - spans[low - 1].start
        }
        /// Positive where more than half the window is covered. Linear between the points below.
        func margin(_ t: TimeInterval) -> TimeInterval {
            let from = max(0, t - half), to = min(length, t + half)
            return covered(until: to) - covered(until: from) - (to - from) / 2
        }
        let edges = spans.flatMap { [$0.start, $0.end] }
        let points = Set((edges + [0, length]).flatMap { [$0 - half, $0, $0 + half] }).filter { (0...length).contains($0) }.sorted()
        /// Rounding can move a crossing by a hair from the real edge it stands for.
        func snapped(_ t: TimeInterval) -> TimeInterval { edges.first { abs($0 - t) < 0.001 } ?? t }

        var result: [DateInterval] = []
        for (from, to) in zip(points, points.dropFirst()) {
            let a = margin(from), b = margin(to)
            let tiny = 1e-6
            guard a > tiny || b > tiny else { continue }
            let crossing = a == b ? from : from + a / (a - b) * (to - from)
            let start = a > tiny ? from : crossing, end = b > tiny ? to : crossing
            result.append(DateInterval(start: bounds.start.addingTimeInterval(snapped(start)),
                                       end: bounds.start.addingTimeInterval(max(snapped(start), snapped(end)))))
        }
        return union(result)
    }
}
