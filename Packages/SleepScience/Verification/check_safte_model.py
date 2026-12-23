"""Check the --safte report independently with Python 3's standard library.

SAFTE, Hursh et al., "Fatigue Models for Applied Research in Warfighting",
Aviat Space Environ Med 2004;75(3 Suppl):A44-53. The original fixed-capacity
equations 1-8 from the authors' proof, transcribed here from the paper and not
from the Swift code:

    R(t+1) = R(t) - 0.5            awake, units per minute        Eq 1
    R(t+1) = R(t) + SI(t)          asleep                         Eq 2
    SI     = 0.0026564*(2880-R) - 0.55*c, capped above at 4.4      Eqs 3-4
    SI     = 0 for the first 5 minutes of a bout                   Eq 4 note
    I(t)   = -5*exp(-0.04*t/SI_wake), t = 0..120 minutes awake     Eq 5
    c(T)   = cos(2pi(T-18)/24) + 0.5*cos(4pi(T-21)/24)             Eq 6
    E      = 100*R/2880 + (7 + 5*(2880-R)/2880)*c + I              Eqs 7-8

Three things the paper does not settle are filled in by the best estimates in
docs/SCIENCE.md section 4.1.1, which this script applies in the same way the app
does: the restoration rate is floored at 0 and the level kept within 0 to 2880
units; inertia after a bout that restored nothing is the limit of Eq. 5, so the
full penalty at waking and nothing after; and the phase is held at 18:00.
Where the report says the printed equations give no comparison, that is the
third estimate declining a drifting history, and the row is skipped here too.

Usage, from the repository root:
    swift run --package-path Packages/SleepScience sleep-curve --safte |
      python3 -I Packages/SleepScience/Verification/check_safte_model.py
"""

import sys
from math import cos, exp, pi

CAPACITY = 2880.0
WAKE_DEPLETION = 0.5          # units per waking minute, Eq 1
DEFICIT_FEEDBACK = 0.0026564  # per unit per minute, Eq 3
OSCILLATOR_WEIGHT = 0.55      # Eq 4
INTENSITY_CAP = 4.4           # Eq 4
DELAY_MINUTES = 5             # paragraph before Eq 5
INERTIA_MAGNITUDE = 5.0       # Eq 5
INERTIA_DECAY = 0.04          # Eq 5
INERTIA_WINDOW = 120.0        # Eq 5
PHASE = 18.0                  # Eq 6
SECOND_WEIGHT = 0.5           # Eq 6
SECOND_OFFSET = 3.0           # Eq 6
AMPLITUDE_AT_CAPACITY = 7.0   # Eqs 7-8
AMPLITUDE_FROM_DEFICIT = 5.0  # Eqs 7-8

TOLERANCE = 2e-3


def circadian(clock_hours):
    """Equation 6."""
    return (cos(2 * pi * (clock_hours - PHASE) / 24)
            + SECOND_WEIGHT * cos(4 * pi * (clock_hours - PHASE - SECOND_OFFSET) / 24))


def intensity(reservoir, clock_hours, bounded=True):
    """Equations 3 and 4, with the floor of gap 1 when `bounded`."""
    raw = DEFICIT_FEEDBACK * (CAPACITY - reservoir) - OSCILLATOR_WEIGHT * circadian(clock_hours)
    capped = min(raw, INTENSITY_CAP)
    return max(0.0, capped) if bounded else capped


def hold(reservoir, bounded=True):
    """Gap 1: the level stays within the 0 to 2880 units the paper defines."""
    return min(max(reservoir, 0.0), CAPACITY) if bounded else reservoir


def inertia(minutes_awake, intensity_at_wake, bounded=True):
    """Equation 5, with the zero-rate limit of gap 2 when `bounded`."""
    if minutes_awake < 0 or minutes_awake > INERTIA_WINDOW:
        return 0.0
    if intensity_at_wake <= 0:
        if not bounded:
            return 0.0
        return -INERTIA_MAGNITUDE if minutes_awake == 0 else 0.0
    return -INERTIA_MAGNITUDE * exp(-INERTIA_DECAY * minutes_awake / intensity_at_wake)


def effectiveness(reservoir, clock_hours):
    """Equations 7 and 8, without inertia."""
    deficit = CAPACITY - reservoir
    return (100 * reservoir / CAPACITY
            + (AMPLITUDE_AT_CAPACITY + AMPLITUDE_FROM_DEFICIT * deficit / CAPACITY)
            * circadian(clock_hours))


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


def habitual_bedtime(nights, need_hours=8.0):
    """The app's initial condition: the habitual need centred on the median
    midpoint of the history, so one unusual night cannot set the start."""
    reference = ((nights[0][0] + nights[0][1]) / 2) % 24
    offsets = []
    for begin, end in nights:
        raw = (((begin + end) / 2) % 24 - reference) % 24
        if raw > 12:
            raw -= 24
        offsets.append(raw)
    offsets.sort()
    middle = len(offsets) // 2
    median = offsets[middle] if len(offsets) % 2 else (offsets[middle - 1] + offsets[middle]) / 2
    return ((reference + median) % 24 - need_hours / 2) % 24


def settled(bedtime, need_hours=8.0, bounded=True):
    """Iterate one day of the habitual routine until the reservoir repeats."""
    reservoir = CAPACITY
    asleep = int(round(need_hours * 60))
    previous = None
    for _ in range(400):
        clock = bedtime
        for minute in range(asleep):
            rate = 0.0 if minute < DELAY_MINUTES else intensity(reservoir, clock, bounded)
            reservoir = hold(reservoir + rate, bounded)
            clock = (clock + 1 / 60.0) % 24
        reservoir = hold(reservoir - WAKE_DEPLETION * (1440 - asleep), bounded)
        if previous is not None and abs(reservoir - previous) < 1e-9:
            break
        previous = reservoir
    return reservoir


def simulate(name, sample_minutes, bounded=True):
    """Effectiveness at each requested minute, counted on the preset's own clock.

    Minute 0 is midnight before the first night's onset, matching preset_nights.
    """
    nights = preset_nights(name)
    reservoir = settled(habitual_bedtime(nights), bounded=bounded)
    start = int(round(nights[0][0] * 60))
    wanted = sorted(set(sample_minutes))
    results = {}
    minute = start
    into_bout = None
    since_wake = None
    rate_at_wake = 0.0
    rate = 0.0
    index = 0
    while index < len(wanted):
        clock = (minute / 60.0) % 24
        asleep = any(begin * 60 <= minute < end * 60 for begin, end in nights)
        if asleep:
            into_bout = 0 if into_bout is None else into_bout
            since_wake = None
            rate = 0.0 if into_bout < DELAY_MINUTES else intensity(reservoir, clock, bounded)
            rate_at_wake = rate
        else:
            if into_bout is not None:
                into_bout = None
                since_wake = 0
            rate = -WAKE_DEPLETION

        while index < len(wanted) and wanted[index] < minute + 1:
            target = wanted[index]
            fraction = target - minute
            level = hold(reservoir + rate * fraction, bounded)
            penalty = 0.0
            if not asleep and since_wake is not None:
                penalty = inertia(since_wake + fraction, rate_at_wake, bounded)
            results[target] = (effectiveness(level, (target / 60.0) % 24) + penalty,
                               100 * level / CAPACITY)
            index += 1

        reservoir = hold(reservoir + rate, bounded)
        if into_bout is not None:
            into_bout += 1
        if since_wake is not None:
            since_wake += 1
        minute += 1
    return results


# The CLI prints the day on which the 21st night ends, whether or not that preset
# has a 21st night: the deprived one deliberately has none.
TARGET_DAY = 20


def clock_minute(name, text, day_offset=0):
    """A HH:MM on the report's final day, as minutes on the preset's own clock."""
    del name                                            # every preset shares the printed day
    hour, minute = (int(part) for part in text.split(":"))
    return (TARGET_DAY + day_offset) * 1440 + hour * 60 + minute


def check(failures, label, expected, actual, tolerance=TOLERANCE):
    if abs(expected - actual) > tolerance:
        failures.append("%s: report %.3f, recomputed %.3f" % (label, expected, actual))


def main():
    text = sys.stdin.read()
    if not text.strip():
        raise SystemExit("pipe the output of: sleep-curve --safte")
    sections = [[line for line in block.splitlines() if line and not line.startswith("#")]
                for block in text.split("\n\n")]
    if len(sections) < 4:
        raise SystemExit("unexpected report: wanted four sections, got %d" % len(sections))
    failures = []
    checked = 0

    # 1. Day summary: the value at waking, at bedtime, and the reservoir at waking.
    for row in sections[0][1:]:
        name, wake, bedtime, at_wake, at_bed = row.split(",")[:5]
        reservoir_at_wake = float(row.split(",")[9])
        bedtime_offset = 1 if int(bedtime.split(":")[0]) < 12 else 0
        minutes = [clock_minute(name, wake), clock_minute(name, bedtime, bedtime_offset)]
        values = simulate(name, minutes)
        check(failures, "%s at waking" % name, float(at_wake), values[minutes[0]][0])
        check(failures, "%s at bedtime" % name, float(at_bed), values[minutes[1]][0])
        check(failures, "%s reservoir at waking" % name, reservoir_at_wake, values[minutes[0]][1])
        checked += 3

    # 2. The turning points of the waking day, which is why this model is here.
    for row in sections[1][1:]:
        name, kind, time, value = row.split(",")
        minute = clock_minute(name, time)
        neighbours = simulate(name, [minute - 1, minute, minute + 1])
        here = neighbours[minute][0]
        check(failures, "%s %s at %s" % (name, kind, time), float(value), here)
        before, after = neighbours[minute - 1][0], neighbours[minute + 1][0]
        if kind == "max" and not (here > before and here > after):
            failures.append("%s at %s is not a local maximum" % (name, time))
        if kind == "min" and not (here < before and here < after):
            failures.append("%s at %s is not a local minimum" % (name, time))
        checked += 2

    # 3. Noon on each night of the short preset.
    noons = {int(row.split(",")[0]): float(row.split(",")[1]) for row in sections[2][1:]}
    minutes = {night: (TARGET_DAY - (14 - night)) * 1440 + 12 * 60 for night in noons}
    values = simulate("short", list(minutes.values()))
    for night, reported in sorted(noons.items()):
        check(failures, "short preset, noon of night %d" % night, reported, values[minutes[night]][0])
        checked += 1

    # 4. What the bounded-restoration estimate is worth against the printed equations.
    for row in sections[3][1:]:
        parts = row.split(",")
        name = parts[0]
        if parts[1].startswith("no comparison"):
            # Gap 3 declining a drifting history; the report says so and there is nothing to check.
            continue
        wake = next(r.split(",")[1] for r in sections[0][1:] if r.startswith(name + ","))
        bedtime = next(r.split(",")[2] for r in sections[0][1:] if r.startswith(name + ","))
        bedtime_offset = 1 if int(bedtime.split(":")[0]) < 12 else 0
        first = clock_minute(name, wake, -1)
        last = clock_minute(name, bedtime, bedtime_offset)
        grid = list(range(first, last + 1, 5))
        bounded = simulate(name, grid, bounded=True)
        printed = simulate(name, grid, bounded=False)
        difference = max(abs(bounded[m][0] - printed[m][0]) for m in grid)
        check(failures, "%s difference from the printed equations" % name, float(parts[1]), difference)
        check(failures, "%s lowest reservoir" % name, float(parts[2]),
              min(bounded[m][1] for m in grid))
        check(failures, "%s highest printed reservoir" % name, float(parts[4]),
              max(printed[m][1] for m in grid))
        checked += 3

    if failures:
        print("%d of %d checks did not match:" % (len(failures), checked))
        for failure in failures:
            print("  " + failure)
        raise SystemExit(1)
    print("All %d checks matched the app's report." % checked)


if __name__ == "__main__":
    main()
