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


def audit(lines):
    if not __debug__:
        raise SystemExit("Run without -O so verification assertions are active.")
    app_phases = {"regular": 16.8, "short": 17.8, "shifted": 18.8, "deprived": 16.8}
    groups = {"morning": 14.61, "intermediate": 15.28, "evening": 15.95, "extremeEvening": 16.62}
    curves = {name: homeostatic_curve(name) for name in app_phases}
    peaks = {}
    half_hour_loss = []
    offsets = []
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

        peak = max(range(min(series), max(series) + 1, 5), key=score)
        fine = max(series, key=score)
        peaks[preset, variant] = peak
        assert local_time(peak) == row["peak_local"], (preset, variant, local_time(peak), row["peak_local"])
        assert int(row["minutes_from_app_peak"]) == peak - peaks[preset, "app"]
        offsets.append(abs(fine - peak))
        half_hour_loss.extend(score(peak) - score(peak + diff) for diff in (-30, 30))

    assert len(peaks) == 40, f"Expected 40 rows, received {len(peaks)}"
    print(f"All 40 peaks matched. Largest shift on a one-minute grid was {max(offsets)} min.")
    print(f"Decrease at ±30 min in raw units was {min(half_hour_loss):.5f} to {max(half_hour_loss):.5f}.")


if __name__ == "__main__":
    audit(sys.stdin)
