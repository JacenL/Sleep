"""Check the --ump report independently with Python 3's standard library.

The unified model of performance (UMP), Ramakrishnan et al.:
  Sleep 2016;39(1):249-262, Table 2 (equations 1-5b) and the study T1 fit;
  Sleep 2016;39(10):1827-1841, Table 2 (equations 1-6b) and Table 3 (parameters).
  https://doi.org/10.5665/sleep.5358 and https://doi.org/10.5665/sleep.6164

The equations are transcribed here from the papers, not from the Swift code,
and integrated with fourth-order Runge-Kutta on a one-minute grid, which is a
different method from the piecewise-analytic one the app uses. Only synthetic
presets are read. Output is predicted lapses on a 10-minute PVT; the level is
only meaningful as a comparison within one run (both papers add a per-study
constant to the model's output before comparing it with data).

Usage, from the repository root:
    swift run --package-path Packages/SleepScience sleep-curve --ump |
      python3 -I Packages/SleepScience/Verification/check_ump.py
"""

import sys
from math import exp, log, pi, sin

# 2016;39(10) Table 3, "Lapse" column.
U = 18.4            # upper asymptote of S, lapses
TAU_W = 40.0        # time constant of rising sleep pressure awake, h
TAU_S = 2.1         # time constant of falling sleep pressure asleep, h
KAPPA = 3.3         # circadian amplitude, lapses
PHI = 2.3           # circadian phase, h of local clock time
TAU_LA = 7.0 * 24   # time constant of sleep debt, h (7.0 d)
DEBT_FLOOR = -0.11  # 2016;39(10) equation 5: L is held at or above -0.11 U
HARMONICS = (0.97, 0.22, 0.07, 0.03, 0.001)   # equation 2, a1..a5
PERIOD = 24.0

# 2016;39(10) Table 3, caffeine rows, for lapses. Doses are in grams.
M0 = 9.86           # amplitude slope, 1/g
K0 = 0.49           # basal elimination rate, 1/h
Z = 1.63            # decay constant, 1/g
KA_SWALLOWED = 2.06  # absorption rate of a capsule, 1/h


def circadian(clock_hours):
    """Equation 2."""
    return sum(a * sin((i + 1) * 2 * pi * (clock_hours + PHI) / PERIOD)
               for i, a in enumerate(HARMONICS))


def caffeine_factor(hours_since, grams, ka=KA_SWALLOWED):
    """Equations 6a and 6b, for one dose. Below 1 means better performance."""
    if hours_since < 0 or grams <= 0:
        return 1.0
    kc = K0 * exp(-Z * grams)
    shape = (ka / (ka - kc)) * (exp(-kc * hours_since) - exp(-ka * hours_since))
    return 1.0 / (1.0 + M0 * grams * shape)


def step_minute(state, asleep):
    """One minute of equations 3, 4, 5a and 5b with RK4."""
    s, debt = state
    loss = -2.0 if asleep else 1.0

    def rates(s_value, debt_value):
        lower = max(debt_value, DEBT_FLOOR) * U
        d_debt = (loss - debt_value) / TAU_LA
        d_s = (lower - s_value) / TAU_S if asleep else (U - s_value) / TAU_W
        return d_s / 60.0, d_debt / 60.0

    k1 = rates(s, debt)
    k2 = rates(s + k1[0] / 2, debt + k1[1] / 2)
    k3 = rates(s + k2[0] / 2, debt + k2[1] / 2)
    k4 = rates(s + k3[0], debt + k3[1])
    s += (k1[0] + 2 * k2[0] + 2 * k3[0] + k4[0]) / 6
    debt += (k1[1] + 2 * k2[1] + 2 * k3[1] + k4[1]) / 6
    return s, max(debt, DEBT_FLOOR)


def settled(hours_in_bed):
    """The state at waking on a routine repeated until it stops changing."""
    state = (0.5, 0.0)
    awake = round((24 - hours_in_bed) * 60)
    asleep = round(hours_in_bed * 60)
    for _ in range(400):
        before = state
        for _ in range(awake):
            state = step_minute(state, False)
        for _ in range(asleep):
            state = step_minute(state, True)
        if abs(state[0] - before[0]) < 1e-12 and abs(state[1] - before[1]) < 1e-12:
            break
    return state


def preset_nights(name):
    """The same 21 invented nights the CLI uses, as (start, end) hours from
    midnight before the first night's onset. Night 21 ends on the printed day."""
    nights = []
    for index in range(21):
        day = index * 24
        if name == "regular":
            onset, hours = day - 1, 8
        elif name == "short":
            onset, hours = (day - 1, 8) if index < 7 else (day + 1, 6)
        elif name == "deprived":
            if index == 20:
                continue
            onset, hours = day - 1, 8
        elif name == "shifted":
            onset, hours = (day - 1, 8) if index < 7 else (day + 1, 8)
        else:
            raise SystemExit("unknown preset " + name)
        nights.append((onset, onset + hours))
    return nights


def curve(name, from_hours, to_hours, doses=(), step_minutes=5):
    """Lapses from the settled routine through the preset, sampled on a grid.

    Hours are counted from midnight at the start of the first night's civil day,
    so 23:00 the evening before day 1 is hour -1. The routine before the first
    night ends 16 h before its onset, as in the CLI.
    """
    nights = preset_nights(name)
    start = nights[0][0] - 16
    state = settled(8)
    minutes = round(start * 60)

    def asleep_at(minute):
        hour = minute / 60.0
        return any(begin <= hour < end for begin, end in nights)

    rows = []
    sample = round(from_hours * 60)
    while sample <= round(to_hours * 60):
        while minutes < sample:
            state = step_minute(state, asleep_at(minutes))
            minutes += 1
        clock = (minutes / 60.0) % 24
        p0 = state[0] + KAPPA * circadian(clock)
        factor = 1.0
        for dose_hours, grams in doses:
            factor *= caffeine_factor(minutes / 60.0 - dose_hours, grams)
        rows.append((minutes / 60.0, p0 * factor, p0, factor, state[1]))
        sample += step_minutes
    return rows


def main():
    text = sys.stdin.read()
    if not text.strip():
        raise SystemExit("pipe the output of: sleep-curve --ump")
    rows = [line.split(",") for line in text.splitlines()
            if line and not line.startswith("#") and not line[0].isalpha() or
            (line[:1].isalpha() and line.split(",")[0] in
             {"regular", "short", "deprived", "shifted"})]
    printed = {row[0]: row for row in rows if row and row[0] in
               {"regular", "short", "deprived", "shifted"}}
    if len(printed) != 4:
        raise SystemExit("expected the four preset rows in the report")

    failures = []
    # Wake and bedtime per preset, in hours from midnight of the printed day,
    # which is the 21st night's wake date. The window matches the app's.
    windows = {"regular": (20 * 24 + 7, 20 * 24 + 23),
               "short": (20 * 24 + 7, 20 * 24 + 25),
               "deprived": (20 * 24 + 7, 20 * 24 + 23),
               "shifted": (20 * 24 + 9, 20 * 24 + 25)}
    for name, (wake, bedtime) in windows.items():
        rows = curve(name, wake, bedtime)
        at_wake, at_bed = rows[0][1], rows[-1][1]
        best = min(rows, key=lambda row: row[1])
        worst = max(rows, key=lambda row: row[1])
        expected = printed[name]
        checks = [("lapses_at_wake", at_wake, float(expected[3])),
                  ("lapses_at_bedtime", at_bed, float(expected[4])),
                  ("best", best[1], float(expected[6])),
                  ("worst", worst[1], float(expected[8])),
                  ("debt_at_wake", rows[0][4], float(expected[9]))]
        for label, mine, theirs in checks:
            if abs(mine - theirs) > 0.02:
                failures.append(f"{name} {label}: python {mine:.3f} vs app {theirs:.3f}")
        best_clock = f"{int(best[0] % 24):02d}:{int(round((best[0] % 1) * 60)) % 60:02d}"
        if best_clock != expected[5]:
            failures.append(f"{name} best time: python {best_clock} vs app {expected[5]}")
        print(f"{name}: wake {at_wake:.3f}, bedtime {at_bed:.3f}, "
              f"best {best[1]:.3f} at {best_clock}, worst {worst[1]:.3f}, debt {rows[0][4]:+.4f}")

    # The caffeine factor's peak: d/dt of equation 6a is zero at ln(ka/kc)/(ka - kc).
    for milligrams in (100, 200, 400, 600):
        grams = milligrams / 1000
        kc = K0 * exp(-Z * grams)
        peak_hours = log(KA_SWALLOWED / kc) / (KA_SWALLOWED - kc)
        best = caffeine_factor(peak_hours, grams)
        # A one-minute grid cannot land on the analytic peak, only beside it.
        grid = min((caffeine_factor(minute / 60, grams) for minute in range(0, 481)))
        if abs(best - grid) > 1e-3 or best > grid:
            failures.append(f"{milligrams} mg: analytic peak {best:.4f} vs grid {grid:.4f}")
        print(f"{milligrams:3d} mg: strongest {best:.3f} at {peak_hours:.2f} h, "
              f"still {caffeine_factor(8, grams):.3f} after 8 h")

    # Chronic restriction has to keep worsening: that is why this model is here.
    noon = [curve("short", 20 * 24 + 12 - 24 * (14 - night), 20 * 24 + 12 - 24 * (14 - night))[0][1]
            for night in (1, 7, 14)]
    print(f"short preset at noon: night 1 {noon[0]:.3f}, night 7 {noon[1]:.3f}, night 14 {noon[2]:.3f}")
    if not noon[0] < noon[1] < noon[2]:
        failures.append("restriction should keep worsening across the fortnight")

    if failures:
        print("\nFAILED")
        for failure in failures:
            print(" -", failure)
        raise SystemExit(1)
    print("\nAll checks matched the app's report.")


if __name__ == "__main__":
    main()
