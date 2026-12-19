"""Check the examples in Hursh et al. (2004), fixed capacity only.

Fatigue Models for Applied Research in Warfighting, proof pp. 2–6, Eqs. 1–8.
https://www.saftefast.com/_files/ugd/c8faa9_f15f93c5a92b4038af0a047e0d9098df.pdf

No fitted inputs, patent rules, phase updates or Eq. 10. The reported minimum
is not an input. See docs/RESEARCH.md for the limits of these numerical bounds.
"""

from math import cos, exp, isclose, pi, sqrt


CAPACITY, USE = 2880, 0.5  # Eq. 1, units and units/min.
FEEDBACK, PROPENSITY, CAP = 0.0026564, 0.55, 4.4  # Eqs. 2–4, /min and units/min.
DELAY = 5  # Fragmentation paragraph before Eq. 5, minutes per new sleep bout.
PENALTY, DECAY, WINDOW = 5, 0.04, 120  # Eq. 5, points, decay factor, minutes.
DAY, PHASE, SHIFT, BETA = 24 * 60, 18 * 60, 3 * 60, 0.5  # Eq. 6, minutes.
BASE, EXTRA = 7, 5  # Eq. 8, percentage points.
SLEEP, DAYS = 4 * 60, 7  # p. 6, Equilibrium states.
AWAKE = DAY - SLEEP


def oscillator(minute):
    return cos(2 * pi * (minute - PHASE) / DAY) + BETA * cos(
        4 * pi * (minute - PHASE - SHIFT) / DAY
    )


def raw_intensity(level, c):
    return FEEDBACK * (CAPACITY - level) - PROPENSITY * c


def intensity(level, c):
    si = raw_intensity(level, c)
    if si <= 0:
        raise ValueError("No verified lower rule for sleep intensity")
    return min(CAP, si)


def sleep(level, samples):
    # Each call starts at sleep onset, including a return to sleep.
    for c in samples[DELAY:]:
        level += intensity(level, c)
        if level > CAPACITY:
            raise ValueError("Check would need an overfill rule")
    return level


def inertia(elapsed, si):
    if si <= 0:
        raise ValueError("Eq. 5 needs positive intensity at awakening")
    return -PENALTY * exp(-DECAY * elapsed / si) if elapsed <= WINDOW else 0


def effectiveness(level, c):
    # Eqs. 7–8 before adding transient inertia.
    deficit = (CAPACITY - level) / CAPACITY
    return 100 * (1 - deficit) + (BASE + EXTRA * deficit) * c


def seventh_wake(night):
    # First wake is unknown. Even an empty start gets the lower amount.
    # The upper bound gives the first wake every unit the reservoir can hold.
    low, high = sleep(0, night), CAPACITY
    for _ in range(1, DAYS):
        if low < AWAKE * USE:
            raise ValueError("Check would need a depletion rule")
        low = sleep(low - AWAKE * USE, night)
        high = sleep(high - AWAKE * USE, night)
    return low, high


def unknown_phase(limit):
    # Use opposite extremes for sleep and wake to allow any phase history.
    # Eq. 5 can cost at most five points for SI > 0.
    low, _ = seventh_wake([limit] * SLEEP)
    _, high = seventh_wake([-limit] * SLEEP)
    lower = min(
        effectiveness(low - USE * t, -limit) - (PENALTY if t <= WINDOW else 0)
        for t in range(AWAKE)
    )
    # The minimum cannot exceed even the last waking sample.
    upper = effectiveness(high - USE * (AWAKE - 1), limit)
    return lower, upper


def minimum_sample(level, wake):
    # Evaluate SI at the wake boundary, then hold that value for Eq. 5.
    si = intensity(level, wake[0])
    return min(
        (effectiveness(level - USE * t, c) + inertia(t, si), t)
        for t, c in enumerate(wake)
    )


def fixed_phase(clock):
    # Rotate the entire day. Never pick or rank a bedtime by target error.
    for start in range(DAY):
        cycle = clock[start:] + clock[:start]
        low, high = seventh_wake(cycle[:SLEEP])
        wake = cycle[SLEEP:]
        yield minimum_sample(low, wake)[0], minimum_sample(high, wake)[0]


def hhmm(minute):
    h, m = divmod(minute % DAY, 60)
    return f"{h:02d}:{m:02d}"


def full_start(clock, start, duration, *, literal=False):
    """Day one starts at a full wake. Report the seventh waking interval.

    Only the separate eight-hour arithmetic comparison continues through
    invalid intermediate states. Never evaluate Eq. 5 there. Inertia affects
    the output, not the next reservoir level (Eqs. 1–4, 7).
    """
    cycle = clock[start:] + clock[:start]
    night, wake = cycle[:duration], cycle[duration:]
    level = CAPACITY
    first_issue = None
    for _ in range(1, DAYS):
        level -= USE * len(wake)
        if not literal:
            level = sleep(level, night)
            continue
        for minute, c in enumerate(night[DELAY:], DELAY):
            rate = min(CAP, raw_intensity(level, c))
            level += rate
            if first_issue is None and (rate <= 0 or level > CAPACITY):
                issue = "SI <= 0" if rate <= 0 else "R > capacity"
                first_issue = f"{issue} in minute starting {hhmm(start + minute)}"
    value, t = minimum_sample(level, wake)
    return value, hhmm(start + duration + t), first_issue


def other_examples(clock):
    # Page 6 specifies no two-hour start. Cover every minute of the day.
    short = [full_start(clock, start, 120)[0] for start in range(DAY)]
    print(f"Two hours, full first wake, day 7: {min(short):.3f}% to {max(short):.3f}%")
    print(f"  Midnight {short[0]:.3f}%, 23:00 {short[23 * 60]:.3f}% (paper about 19%)")
    print("Eight hours, full first wake, day 7, literal arithmetic only:")
    for hour in (12, 0, 23):
        value, when, issue = full_start(clock, hour * 60, 480, literal=True)
        reference = "66% near 05:00" if hour == 12 else "86% normal"
        print(f"  {hour:02d}:00 sleep, {value:.3f}% at {when} (paper {reference})")
        if issue:
            print(f"    Outside verified domain: {issue}")


def checks(clock, limit):
    assert isclose(min(clock), -limit) and isclose(max(clock), limit)
    assert isclose(clock[4 * 60], -limit)
    assert isclose(clock[20 * 60], limit)
    assert USE * 4 * DAY == CAPACITY  # Eq. 1, 96 hours awake.
    assert intensity(0, 0) == CAP
    assert inertia(0, CAP) == -PENALTY
    assert inertia(WINDOW, CAP) < inertia(WINDOW + 1, CAP) == 0

    # A waking minute between bouts costs USE and starts a fresh delay.
    level = sleep(0, clock[:DELAY + 1]) - USE
    resumed = clock[DELAY + 2:]
    assert sleep(level, resumed[:DELAY]) == level
    assert sleep(level, resumed[:DELAY + 1]) == level + CAP
    loss = USE * AWAKE
    restored = sleep(CAPACITY - loss, [0] * (DELAY + 1))
    assert isclose(restored, CAPACITY - loss + FEEDBACK * loss)

    negative = raw_intensity(CAPACITY, clock[20 * 60])
    assert negative < 0
    for si in (0, negative):
        try:
            inertia(1, si)
        except ValueError:
            continue
        raise AssertionError("Unverified inertia rule")
    print(f"Full at 20:00, raw SI {negative:.6f} units/min")
    print("Zero and negative SI at wake unresolved, excluded from calculations")


def main():
    clock = [oscillator(m) for m in range(DAY)]
    limit = 3 * sqrt(3) / 4  # Eq. 6 extrema, derivation in RESEARCH.md.
    checks(clock, limit)
    loss = USE * AWAKE
    active = SLEEP - DELAY
    print(f"Equilibrium requires {loss:g} units in {active} min = {loss / active:.6f} units/min")
    low, high = unknown_phase(limit)
    print(f"Day 7 waking minimum, outer bounds with unknown phase: {low:.3f}% to {high:.3f}%")
    lows, highs = zip(*fixed_phase(clock))
    assert len(lows) == DAY
    assert all(low <= a <= b <= high for a, b in zip(lows, highs))
    print(f"Fixed phase diagnostic, {len(lows)} repeated sleep starts")
    print(f"Range of lower bounds: {min(lows):.3f}% to {max(lows):.3f}%")
    print(f"Range of upper bounds: {min(highs):.3f}% to {max(highs):.3f}%")
    other_examples(clock)
    print("The published minimum cannot be uniquely reproduced from these inputs.")


if __name__ == "__main__":
    main()
