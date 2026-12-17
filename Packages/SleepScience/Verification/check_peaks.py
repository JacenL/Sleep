"""Check the --variants report independently with Python 3's standard library.

Ingre et al. (2014), doi:10.1371/journal.pone.0108679, equations 1.1–1.8
and results near Figure 6. This test deliberately transcribes the numbers
independently of the Swift implementation. Only synthetic presets are read.
"""

import csv
from math import cos, log, pi
import sys


def advance(level, sleeping):
    """Integrate one minute of braked recovery or wake decay with RK4."""
    def rate(s):
        if sleeping:
            return min(2.1, 14.3 - s) * log(6.34 / 0.3) / 8
        return (2.4 - s) * 0.0353

    a = rate(level) / 60
    b = rate(level + a / 2) / 60
    c = rate(level + b / 2) / 60
    d = rate(level + c) / 60
    return level + (a + 2*b + 2*c + d) / 6


def homeostatic_curve(history):
    # Sixty regular nights establish the limiting state. The last 14
    # follow the preset. Count hours continuously from the preceding 23:00.
    wake = 9 if history == "shifted" else 7
    bedtime = 25 if history in ("short", "shifted") else 23
    level = 8.0
    for day in range(-73, 1):
        later = day >= -13 and bedtime == 25
        start, end = (25, 24 + wake) if later else (23, 31)
        for hour in range(23, 47 if day < 0 else 24 + wake):
            asleep = start <= hour < end and not (day == 0 and history == "deprived")
            for _ in range(60):
                level = advance(level, asleep)
    levels = {}
    for minute in range(wake * 60, bedtime * 60 + 1):
        levels[minute] = level
        level = advance(level, False)
    return levels


def local_time(minute):
    suffix = "+1" if minute >= 1440 else ""
    return f"{(minute // 60) % 24:02}:{minute % 60:02}{suffix}"


def conditional_events(times, score):
    """Check the app's clock and prominence conventions independently.

    A peak passes if each side drops 0.3 before encountering a higher
    value. This tests threshold crossings without computing the bases.
    Negate the scores to apply the same test to dips.
    """
    values = [score(t) for t in times]

    def qualifies(i, sign):
        def drops(direction):
            for j in range(i + direction, len(times) if direction > 0 else -1, direction):
                delta = sign * (values[i] - values[j])
                if delta < 0:
                    return False
                if delta >= 0.3:
                    return True
            return False

        return (sign * (values[i] - values[i-1]) > 0
                and sign * (values[i] - values[i+1]) >= 0
                and drops(-1) and drops(1))

    interior = range(1, len(times) - 1)
    peaks = [times[i] for i in interior if qualifies(i, 1)]
    early = [t for t in peaks if t % 1440 < 14 * 60]
    if not early:
        return ("", "", "")
    morning = max(early, key=score)
    dips = [times[i] for i in interior if morning < times[i] < peaks[-1] and qualifies(i, -1)]
    if not dips:
        return (local_time(morning), "", "")
    dip = min(dips, key=score)
    evening = max((t for t in peaks if t > dip), key=score)
    return tuple(map(local_time, (morning, dip, evening)))


def audit(lines):
    if not __debug__:
        raise SystemExit("Run without -O so verification assertions are active.")
    app_phases = {"regular": 16.8, "short": 17.8, "shifted": 18.8, "deprived": 16.8}
    groups = {"morning": 14.61, "intermediate": 15.28, "evening": 15.95, "extremeEvening": 16.62}
    curves = {name: homeostatic_curve(name) for name in app_phases}
    peaks = {}
    half_hour_loss = []
    offsets = []
    events = []
    changed = []
    # Both sides of the threshold, plus a plateau, exercise outcomes
    # that may be absent in every published-parameter scenario.
    assert conditional_events(range(5), [0, 1, 0, 1, 0].__getitem__) == ("00:01", "00:02", "00:03")
    assert conditional_events(range(5), [0, 1, 0.8, 1, 0].__getitem__) == ("00:01", "", "")
    assert conditional_events(range(4), [0, 0.3, 0.3, 0].__getitem__) == ("00:01", "", "")
    for row in csv.DictReader(line for line in lines if not line.startswith("#")):
        preset, variant = row["preset"], row["variant"]
        series = curves[preset]
        assert (preset, variant) not in peaks
        assert row["window_start"] == local_time(min(series))
        assert row["window_end"] == local_time(max(series))
        if variant == "app":
            phase = app_phases[preset]
        elif variant == "5c":
            phase = 16.8
        else:
            model, group = variant.split("_")
            assert model in ("6c", "6d")
            phase = groups[group]
        assert float(row["phase_hours"]) == phase

        def score(minute):
            angle = pi * (minute / 60 - phase) / 12
            u = 0 if variant.startswith("6d_") else -0.5 - 0.5 * cos(2 * angle + pi / 2)
            return series[minute] + 2.5 * cos(angle) + u

        grid = range(min(series), max(series) + 1, 5)
        peak = max(grid, key=score)
        fine = max(series, key=score)
        expected = conditional_events(grid, score)
        actual = (row["morning_peak"], row["dip"], row["evening_peak"])
        assert actual == expected, (preset, variant, actual, expected)
        events.append(expected)
        finer = conditional_events(range(min(series), max(series) + 1), score)
        if tuple(map(bool, finer)) != tuple(map(bool, expected)):
            changed.append((preset, variant, expected, finer))
        peaks[preset, variant] = peak
        assert local_time(peak) == row["peak_local"], (preset, variant, local_time(peak), row["peak_local"])
        assert int(row["minutes_from_app_peak"]) == peak - peaks[preset, "app"]
        offsets.append(abs(fine - peak))
        half_hour_loss.extend(score(peak) - score(peak + diff) for diff in (-30, 30))

    assert len(peaks) == 40, f"Expected 40 rows, received {len(peaks)}"
    print(f"All 40 peaks matched. Largest shift on a one-minute grid was {max(offsets)} min.")
    print("Confirmed morning peaks, dips and evening peaks:", [sum(map(bool, col)) for col in zip(*events)])
    print("Event classifications changed on a one-minute grid:", changed)
    print(f"Decrease at ±30 min in raw units was {min(half_hour_loss):.5f} to {max(half_hour_loss):.5f}.")


if __name__ == "__main__":
    audit(sys.stdin)
