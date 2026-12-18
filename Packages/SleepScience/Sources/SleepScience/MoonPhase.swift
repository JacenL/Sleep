import Foundation

/// Where the moon is in its cycle, for the drawing on the Sleep screen. No sleep or alertness model uses it.
public enum MoonPhase {
    /// Mean new moon of 2000 January 6, as a Julian date, and the mean length of a lunation in days.
    /// Meeus J. Astronomical Algorithms, 2nd ed. (1998), chapter 49, equation 49.1.
    static let meanNewMoon = 2_451_550.09766
    static let lunation = 29.530588861

    /// 0 at new moon, 0.25 at first quarter, 0.5 at full moon. This is the mean phase. It can differ from the true
    /// phase by up to about 14 hours, which isn't visible in a small drawing.
    public static func cycle(at date: Date) -> Double {
        // The Unix epoch is Julian date 2440587.5.
        let julian = date.timeIntervalSince1970 / 86400 + 2_440_587.5
        let turns = (julian - meanNewMoon) / lunation
        return turns - turns.rounded(.down)
    }
}
